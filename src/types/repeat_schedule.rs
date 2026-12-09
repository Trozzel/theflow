use crate::DbInt;
use crate::db::datetime::CompletableDateTime;

use crate::db::FromRow;
use crate::types::completable::error::TypeError;
use rrule::RRuleSet;
use rusqlite::Row;
use std::cell::Cell;

use std::str::FromStr;

/*
    uniqueId              INTEGER PRIMARY KEY,
    rruleSet              TEXT NOT NULL CHECK (length(trim(rruleSet)) > 0),
    scheduleMode          TEXT NOT NULL
                          CHECK (scheduleMode IN ('Regularly', 'FromCompletion')),
    basedOnDate           TEXT NOT NULL
                          CHECK (basedOnDate IN ('Due', 'Deferred')),
    remainingCompletions  INTEGER CHECK (remainingCompletions >= 0),
    CHECK (instr(upper(rruleSet), 'COUNT=') = 0),
    CHECK (remainingCompletions IS NULL OR instr(upper(rruleSet), 'UNTIL=') = 0)
*/
#[derive(Debug, Clone)]
pub struct RepeatSchedule {
    pub rrule_set: RRuleSet,
    pub schedule_mode: RepeatScheduleMode,
    pub based_on_date: RepeatScheduleBasedOnDate,
    pub remaining_completions: Option<Cell<DbInt>>,
}

impl FromRow for RepeatSchedule {
    fn from_row(row: &Row<'_>) -> rusqlite::Result<Self> {
        Ok(RepeatSchedule {
            remaining_completions: row
                .get::<_, Option<DbInt>>("remainingCompletions")?
                .map(Cell::new),
            based_on_date: RepeatScheduleBasedOnDate::from_row(row)?,
            rrule_set: RRuleSet::from_row(row)?,
            schedule_mode: RepeatScheduleMode::from_row(row)?,
        })
    }
}

impl RepeatSchedule {
    pub fn next_after(&self, date: &CompletableDateTime) -> Option<CompletableDateTime> {
        self.rrule_set
            .into_iter()
            .find(|candidate| candidate > date)
            .map(|dt| dt.to_utc())
    }
}

impl ToString for RepeatScheduleMode {
    fn to_string(&self) -> String {
        match self {
            Self::Regularly => String::from("Regularly"),
            Self::FromCompletion => String::from("FromCompletion"),
        }
    }
}

// REPEAT SCHEDULE BASED ON DATE
//================================================================================================//
#[derive(Debug, Clone, Copy)]
pub enum RepeatScheduleBasedOnDate {
    Due,
    Deferred,
}

impl ToString for RepeatScheduleBasedOnDate {
    fn to_string(&self) -> String {
        match self {
            RepeatScheduleBasedOnDate::Deferred => String::from("Deferred"),
            RepeatScheduleBasedOnDate::Due => String::from("Due"),
        }
    }
}

impl FromStr for RepeatScheduleBasedOnDate {
    type Err = TypeError;
    fn from_str(s: &str) -> Result<Self, Self::Err> {
        match s.to_lowercase().as_str() {
            "deferred" => Ok(Self::Deferred),
            "due" => Ok(Self::Due),
            invalid => Err(Self::Err {
                // CRITICAL: the name of the tf_type must equal the sql field name
                tf_type: String::from("basedOnDate"),
                message: format!("{invalid} is invalid repeat schedule based on mode"),
            }),
        }
    }
}

impl FromRow for RepeatScheduleBasedOnDate {
    fn from_row(row: &Row<'_>) -> rusqlite::Result<Self> {
        row.get::<_, String>("basedOnDate")?
            .parse::<RepeatScheduleBasedOnDate>()
            .map_err(|err| {
                rusqlite::Error::FromSqlConversionFailure(
                    row.as_ref().column_index("basedOnDate").unwrap_or(0),
                    rusqlite::types::Type::Text,
                    Box::new(err),
                )
            })
    }
}

// DEFERRED AND DUE
//================================================================================================//
/// Repeat schedules require either a Due or Deferred date
pub struct DeferredAndDue(
    pub Option<CompletableDateTime>,
    pub Option<CompletableDateTime>,
);

// REPEAT SCHEDULE TARGET (Task or Project)
//================================================================================================//
#[derive(Debug, Copy, Clone)]
pub enum RepeatScheduleTarget {
    Task,
    Project,
}

impl FromStr for RepeatScheduleTarget {
    type Err = TypeError;
    fn from_str(s: &str) -> Result<Self, Self::Err> {
        match s.to_lowercase().as_str() {
            "task" => Ok(Self::Task),
            "project" => Ok(Self::Project),
            invalid => Err(Self::Err {
                // CRITICAL: the name of the tf_type must equal the sql field name
                tf_type: "repeat target".into(),
                message: format!("{invalid} is invalid repeat schedule target"),
            }),
        }
    }
}

// REPEAT SCHEDULE MODE
//================================================================================================//
#[derive(Debug, Copy, Clone)]
pub enum RepeatScheduleMode {
    Regularly,
    FromCompletion,
}

impl FromStr for RepeatScheduleMode {
    type Err = TypeError;
    fn from_str(s: &str) -> Result<Self, Self::Err> {
        match s {
            "Regularly" => Ok(Self::Regularly),
            "FromCompletion" => Ok(Self::FromCompletion),
            invalid => Err(Self::Err {
                // ⚠️ CRITICAL: the name of the tf_type must equal the sql field name
                tf_type: String::from("scheduleMode"),
                message: format!("{invalid} is invalid repeat schedule mode"),
            }),
        }
    }
}

impl FromRow for RepeatScheduleMode {
    fn from_row(row: &Row<'_>) -> rusqlite::Result<Self> {
        row.get::<_, String>("scheduleMode")?
            .parse::<RepeatScheduleMode>()
            .map_err(|err| {
                rusqlite::Error::FromSqlConversionFailure(
                    row.as_ref().column_index("scheduleMode").unwrap_or(0),
                    rusqlite::types::Type::Text,
                    Box::new(err),
                )
            })
    }
}

// FromRow FOR RRULESET
//================================================================================================//
impl FromRow for RRuleSet {
    fn from_row(row: &Row<'_>) -> rusqlite::Result<Self> {
        const COLUMN_NAME: &str = "rruleSet";
        let index = row.as_ref().column_index(COLUMN_NAME)?;
        let rrule_set_string: String = row.get(COLUMN_NAME)?;
        RRuleSet::from_str(&rrule_set_string).map_err(|err| {
            rusqlite::Error::FromSqlConversionFailure(
                index,
                rusqlite::types::Type::Text,
                Box::new(err),
            )
        })
    }
}
