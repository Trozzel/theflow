use super::{FromRow, raw_queries::*, sqlite_db::Db};
use crate::types::repeat_schedule::{
    RepeatSchedule, RepeatScheduleBasedOnDate, RepeatScheduleMode,
};
use chrono::{DateTime, Days, NaiveDate, TimeZone, Utc};
use chrono_tz::Tz;
use rrule::{RRule, RRuleSet, Unvalidated};
use rusqlite::{Connection, Result, named_params};
use serde::{Deserialize, Serialize};
use std::cell::Cell;

type ScheduleResult<T> = std::result::Result<T, Box<dyn std::error::Error>>;

#[derive(Clone, Debug, Deserialize, PartialEq, Serialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum RepeatEnd {
    Never,
    OnDate { date: NaiveDate },
    After { completions: i64 },
}

#[derive(Clone, Debug, Deserialize, PartialEq, Serialize)]
pub struct RepeatSettings {
    frequency: String,
    interval: u16,
    mode: String,
    based_on: String,
    weekdays: Vec<String>,
    end: RepeatEnd,
}

#[derive(Default, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum RepeatEdit {
    #[default]
    Keep,
    Remove,
    Set {
        settings: RepeatSettings,
    },
}

pub(super) struct StoredRepeat {
    pub schedule: RepeatSchedule,
    raw: String,
}

impl StoredRepeat {
    pub fn read(conn: &Connection, id: i64) -> Result<Self> {
        conn.query_row(GET_REPEAT_SCHEDULE, [id], |row| {
            Ok(Self {
                schedule: RepeatSchedule::from_row(row)?,
                raw: row.get("rruleSet")?,
            })
        })
    }

    pub fn zone_name(&self) -> String {
        self.schedule
            .rrule_set
            .get_dt_start()
            .timezone()
            .name()
            .to_owned()
    }

    pub fn settings(&self) -> Option<RepeatSettings> {
        let mut lines = self.raw.lines();
        let start = lines.next()?;
        let rule = lines.next()?.strip_prefix("RRULE:")?;
        if !start.starts_with("DTSTART") || lines.next().is_some() {
            return None;
        }
        let mut frequency = None;
        let mut interval = 1;
        let mut weekdays = Vec::new();
        for part in rule.split(';') {
            let (key, value) = part.split_once('=')?;
            match key {
                "FREQ" if matches!(value, "DAILY" | "WEEKLY" | "MONTHLY") => {
                    frequency = Some(value.to_owned());
                }
                "INTERVAL" => interval = value.parse().ok()?,
                "BYDAY" if value.split(',').all(valid_weekday) => {
                    weekdays = value.split(',').map(str::to_owned).collect();
                }
                "UNTIL" => {}
                _ => return None,
            }
        }
        let frequency = frequency?;
        if frequency != "WEEKLY" && !weekdays.is_empty() {
            return None;
        }
        let end = match self.schedule.remaining_completions.as_ref() {
            Some(value) => RepeatEnd::After {
                completions: value.get(),
            },
            None => match self.schedule.rrule_set.get_rrule().first()?.get_until() {
                Some(until) => RepeatEnd::OnDate {
                    date: until
                        .with_timezone(&self.schedule.rrule_set.get_dt_start().timezone())
                        .date_naive(),
                },
                None => RepeatEnd::Never,
            },
        };
        Some(RepeatSettings {
            frequency,
            interval,
            mode: self.schedule.schedule_mode.to_string(),
            based_on: self.schedule.based_on_date.to_string(),
            weekdays,
            end,
        })
    }

    pub fn anchor(
        &self,
        due: Option<DateTime<Utc>>,
        deferred: Option<DateTime<Utc>>,
    ) -> ScheduleResult<DateTime<Utc>> {
        selected_date(self.schedule.based_on_date, due, deferred)
    }

    pub fn build(
        settings: &RepeatSettings,
        zone: Tz,
        due: Option<DateTime<Utc>>,
        deferred: Option<DateTime<Utc>>,
    ) -> ScheduleResult<Self> {
        if settings.interval == 0 {
            return Err("Repeat interval must be at least 1.".into());
        }
        if !matches!(settings.frequency.as_str(), "DAILY" | "WEEKLY" | "MONTHLY")
            || (settings.frequency != "WEEKLY" && !settings.weekdays.is_empty())
            || settings.weekdays.iter().any(|day| !valid_weekday(day))
        {
            return Err("Choose a supported repeat frequency and weekdays.".into());
        }
        let schedule_mode: RepeatScheduleMode = settings.mode.parse()?;
        let based_on_date: RepeatScheduleBasedOnDate = settings.based_on.parse()?;
        let anchor = selected_date(based_on_date, due, deferred)?.with_timezone(&zone);
        let mut raw = format!(
            "{}\nRRULE:FREQ={};INTERVAL={}",
            RRuleSet::new(anchor.with_timezone(&rrule::Tz::from(zone))),
            settings.frequency,
            settings.interval
        );
        if !settings.weekdays.is_empty() {
            raw.push_str(";BYDAY=");
            raw.push_str(&settings.weekdays.join(","));
        }

        let remaining_completions = match settings.end {
            RepeatEnd::Never => None,
            RepeatEnd::After { completions } if completions > 0 => Some(Cell::new(completions)),
            RepeatEnd::After { .. } => return Err("Enter at least 1 completion.".into()),
            RepeatEnd::OnDate { date } => {
                if date < anchor.date_naive() {
                    return Err("The end date must be on or after the date used to repeat.".into());
                }
                let midnight = date
                    .checked_add_days(Days::new(1))
                    .and_then(|date| date.and_hms_opt(0, 0, 0))
                    .ok_or("The end date is out of range.")?;
                // Find the first instant of the next local calendar day, even across a midnight gap.
                let boundary = (0..=48 * 60)
                    .filter_map(|minute| {
                        midnight.checked_add_signed(chrono::TimeDelta::minutes(minute))
                    })
                    .find_map(|local| zone.from_local_datetime(&local).earliest())
                    .ok_or("The end date is out of range.")?;
                raw.push_str(&format!(
                    ";UNTIL={}",
                    (boundary.to_utc() - chrono::TimeDelta::seconds(1)).format("%Y%m%dT%H%M%SZ")
                ));
                None
            }
        };
        let rrule_set = raw.parse()?;
        Ok(Self {
            schedule: RepeatSchedule {
                rrule_set,
                schedule_mode,
                based_on_date,
                remaining_completions,
            },
            raw,
        })
    }

    pub fn insert(&self, conn: &Connection) -> Result<i64> {
        conn.query_row(
            CREATE_REPEAT_SCHEDULE,
            named_params! {
                ":rrule_set": self.raw,
                ":schedule_mode": self.schedule.schedule_mode.to_string(),
                ":based_on_date": self.schedule.based_on_date.to_string(),
                ":remaining_completions": self.schedule.remaining_completions.as_ref().map(Cell::get)
            },
            |row| row.get(0),
        )
    }

    // Completion reads the balance after the SQLite status trigger. Preview reads it beforehand.
    pub fn next(
        &self,
        original: DateTime<Utc>,
        at: DateTime<Utc>,
        preview: bool,
    ) -> Result<Option<DateTime<Utc>>> {
        if self
            .schedule
            .remaining_completions
            .as_ref()
            .is_some_and(|balance| balance.get() <= i64::from(preview))
        {
            return Ok(None);
        }
        let stored_set = &self.schedule.rrule_set;
        let (set, cutoff) = match self.schedule.schedule_mode {
            RepeatScheduleMode::Regularly => return Ok(self.schedule.next_after(&original)),
            RepeatScheduleMode::FromCompletion => {
                let local = at.with_timezone(&stored_set.get_dt_start().timezone());
                let mut rebased = RRuleSet::new(local)
                    .set_rdates(stored_set.get_rdate().clone())
                    .set_exdates(stored_set.get_exdate().clone());
                let raw_rules = self
                    .raw
                    .lines()
                    .filter_map(|line| line.split_once(':'))
                    .filter(|(key, _)| key.eq_ignore_ascii_case("RRULE"))
                    .map(|(_, rule)| rule)
                    .collect::<Vec<_>>();
                // Imported sets can use other formatting. Preserve their parsed rules.
                let editable = self.settings().is_some();
                for (index, rule) in stored_set.get_rrule().iter().enumerate() {
                    if rule.get_until().is_some_and(|until| until <= &local) {
                        continue;
                    }
                    let rule = if editable {
                        raw_rules[index]
                            .parse::<RRule<Unvalidated>>()
                            .and_then(|rule| rule.validate(local))
                            .map_err(|_| rusqlite::Error::InvalidQuery)?
                    } else {
                        rule.clone()
                    };
                    rebased = rebased.rrule(rule);
                }
                (rebased, at)
            }
        };
        Ok(set
            .into_iter()
            .find(|date| date > &cutoff)
            .map(|date| date.to_utc()))
    }
}

fn selected_date(
    based_on: RepeatScheduleBasedOnDate,
    due: Option<DateTime<Utc>>,
    deferred: Option<DateTime<Utc>>,
) -> ScheduleResult<DateTime<Utc>> {
    match based_on {
        RepeatScheduleBasedOnDate::Due => {
            due.ok_or_else(|| "Set a due date to repeat based on Due.".into())
        }
        RepeatScheduleBasedOnDate::Deferred => {
            deferred.ok_or_else(|| "Set a deferred date to repeat based on Deferred.".into())
        }
    }
}

fn valid_weekday(day: &str) -> bool {
    matches!(day, "MO" | "TU" | "WE" | "TH" | "FR" | "SA" | "SU")
}

impl Db {
    pub fn task_repeat(&self, id: Option<i64>) -> Result<Option<serde_json::Value>> {
        id.map(|id| {
            let repeat = StoredRepeat::read(&self.conn, id)?;
            Ok(serde_json::json!({ "zone": repeat.zone_name(), "settings": repeat.settings() }))
        })
        .transpose()
    }
}
