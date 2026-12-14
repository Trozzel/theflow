use super::{
    FromRow,
    app_config::AppPreferences,
    raw_queries::*,
    sqlite_db::Db,
    task_repeat::{RepeatEdit, StoredRepeat},
};
use crate::types::{
    completable::{
        shared::{CompletionApproach, Status},
        task::{FullTaskRecord, optional_date},
    },
    repeat_schedule::RepeatScheduleBasedOnDate,
};
use chrono::{DateTime, Datelike, Days, NaiveDate, NaiveDateTime, NaiveTime, TimeDelta, Utc};
use rusqlite::{Result, Transaction, named_params, params};

pub struct OutlineTask {
    pub project_name: String,
    pub task: FullTaskRecord,
    pub reason: Option<String>,
    pub blocker: Option<String>,
    pub deferred_until: Option<DateTime<Utc>>,
    pub has_active_children: bool,
}

#[derive(serde::Deserialize)]
pub struct CompletionSettings {
    pub approach: CompletionApproach,
    pub complete_with_last: bool,
}

impl Db {
    pub(crate) fn upcoming_reminders(
        &self,
        due: bool,
        minutes: u16,
        deferred: bool,
        now: i64,
    ) -> Result<Vec<serde_json::Value>> {
        self.conn
            .prepare(UPCOMING_REMINDERS)?
            .query_map(
                named_params! {":due": due, ":minutes": minutes, ":deferred": deferred, ":now": now},
                |row| {
                    Ok(serde_json::json!({
                        "id": row.get::<_, String>(0)?,
                        "name": row.get::<_, String>(1)?,
                        "label": row.get::<_, String>(2)?,
                        "fire": row.get::<_, i64>(3)?,
                    }))
                },
            )?
            .collect()
    }

    pub fn available_tasks(&self, at: DateTime<Utc>) -> Result<Vec<FullTaskRecord>> {
        self.conn
            .prepare(AVAILABLE_TASKS)?
            .query_map(
                named_params! {":at": at.to_rfc3339(), ":project_id": None::<i64>,
                ":available_only": true, ":search":None::<String>, ":flagged_only":false},
                FullTaskRecord::from_row,
            )?
            .collect()
    }
    pub fn project_outline(&self, project: i64, at: DateTime<Utc>) -> Result<Vec<OutlineTask>> {
        self.planning_outline(Some(project), false, at)
    }
    pub fn planning_outline(
        &self,
        project: Option<i64>,
        available: bool,
        at: DateTime<Utc>,
    ) -> Result<Vec<OutlineTask>> {
        self.filtered_outline(project, available, at, None, false)
    }

    pub fn search_tasks(&self, query: &str, at: DateTime<Utc>) -> Result<Vec<OutlineTask>> {
        let query = query.trim();
        if query.is_empty() {
            return Ok(Vec::new());
        }
        self.filtered_outline(None, false, at, Some(query), false)
    }

    pub fn flagged_tasks(&self, at: DateTime<Utc>) -> Result<Vec<OutlineTask>> {
        self.filtered_outline(None, false, at, None, true)
    }

    fn filtered_outline(
        &self,
        project: Option<i64>,
        available: bool,
        at: DateTime<Utc>,
        search: Option<&str>,
        flagged: bool,
    ) -> Result<Vec<OutlineTask>> {
        self.conn
            .prepare(AVAILABLE_TASKS)?
            .query_map(
                named_params! {":at": at.to_rfc3339(), ":project_id": project,
                ":available_only": available, ":search":search, ":flagged_only":flagged},
                |row| {
                    Ok(OutlineTask {
                        project_name: row.get("projectName")?,
                        task: FullTaskRecord::from_row(row)?,
                        reason: row.get("reason")?,
                        blocker: row.get("blockerName")?,
                        deferred_until: optional_date(row, "deferredUntil")?,
                        has_active_children: row.get("hasActiveChildren")?,
                    })
                },
            )?
            .collect()
    }

    pub fn set_task_flag(&mut self, id: uuid::Uuid, flagged: bool) -> Result<()> {
        let tx = super::journal::Write::begin(&mut self.conn)?;
        let changed = tx.execute(
            SET_TASK_FLAG,
            named_params! {":uuid":id.to_string(),":flagged":flagged},
        )?;
        if changed == 0 {
            // An idempotent retry succeeds only while the target is still active.
            tx.query_row(
                "SELECT 1 FROM tasks WHERE uuid=? AND status='Active'",
                [id.to_string()],
                |_| Ok(()),
            )?;
        }
        tx.commit()
    }

    pub fn task_history(&self) -> Result<Vec<FullTaskRecord>> {
        self.conn
            .prepare(TASK_HISTORY)?
            .query_map([], FullTaskRecord::from_row)?
            .collect()
    }

    pub fn history_with_projects(&self) -> Result<Vec<(FullTaskRecord, String)>> {
        self.conn
            .prepare(TASK_HISTORY)?
            .query_map([], |r| {
                Ok((FullTaskRecord::from_row(r)?, r.get("projectName")?))
            })?
            .collect()
    }
    pub fn list_tasks(&self, project: i64, parent: Option<i64>) -> Result<Vec<FullTaskRecord>> {
        self.conn
            .prepare("SELECT * FROM tasks WHERE projectId=? AND parentId IS ? ORDER BY sortOrder")?
            .query_map(params![project, parent], FullTaskRecord::from_row)?
            .collect()
    }
    pub fn rename_task(&mut self, uuid: uuid::Uuid, name: &str) -> EditResult<()> {
        self.rename_task_with_tags(uuid, name, &TaskTagAdditions::default())
    }

    pub(crate) fn rename_task_with_tags(
        &mut self,
        uuid: uuid::Uuid,
        name: &str,
        tags: &TaskTagAdditions,
    ) -> EditResult<()> {
        let name = name.trim();
        if name.is_empty() {
            return Err("Enter a task name.".into());
        }
        let tx = super::journal::Write::begin(&mut self.conn)?;
        let current = active_task(&tx, uuid)?;
        if current.name != name {
            tx.execute(
                "UPDATE tasks SET name=? WHERE uniqueId=?",
                params![name, current.unique_id],
            )?;
        }
        tags.attach(&tx, current.unique_id)?;
        tx.commit()?;
        Ok(())
    }

    pub fn delete_task_tree(&mut self, uuid: uuid::Uuid) -> Result<()> {
        let tx = super::journal::Write::begin(&mut self.conn)?;
        let ids = tx
            .prepare(TASK_SUBTREE_DELETION_ORDER)?
            .query_map([uuid.to_string()], |r| r.get::<_, i64>(0))?
            .collect::<Result<Vec<_>>>()?;
        let (root, children) = ids
            .split_last()
            .ok_or(rusqlite::Error::QueryReturnedNoRows)?;
        {
            let mut delete = tx.prepare(DELETE_LEAF_TASK)?;
            for child in children {
                delete.query_row([child], |_| Ok(()))?;
            }
        }
        Self::remove_leaf_and_close_gap(&tx, *root)?;
        tx.commit()
    }

    pub fn delete_leaf_task(&mut self, id: i64) -> Result<()> {
        let tx = super::journal::Write::begin(&mut self.conn)?;
        Self::remove_leaf_and_close_gap(&tx, id)?;
        tx.commit()
    }

    fn remove_leaf_and_close_gap(tx: &Transaction, id: i64) -> Result<()> {
        let (project, parent, position): (i64, Option<i64>, i64) =
            tx.query_row(DELETE_LEAF_TASK, [id], |r| {
                Ok((r.get(1)?, r.get(2)?, r.get(3)?))
            })?;
        tx.execute(CLOSE_TASK_GAP,named_params!{":project_id":project,":parent_id":parent,":deleted_sort_order":position})?;
        Ok(())
    }
    pub fn finish_task(
        &mut self,
        id: i64,
        status: Status,
        at: DateTime<Utc>,
    ) -> Result<Option<i64>> {
        if matches!(status, Status::Active) {
            return Err(rusqlite::Error::InvalidQuery);
        }
        let tx = super::journal::Write::begin(&mut self.conn)?;
        let result = Self::finish_tx(&tx, id, status, at)?;
        tx.commit()?;
        Ok(result)
    }

    fn finish_tx(
        tx: &Transaction,
        id: i64,
        status: Status,
        at: DateTime<Utc>,
    ) -> Result<Option<i64>> {
        let mut current = id;
        let mut result = None;
        loop {
            let task = tx.query_row(GET_TASK, [current], FullTaskRecord::from_row)?;
            if !matches!(task.status, Status::Active) {
                break;
            }
            tx.execute(
                "UPDATE tasks SET status=? WHERE uniqueId=?",
                params![
                    if current == id {
                        status.to_string()
                    } else {
                        "Completed".into()
                    },
                    current
                ],
            )?;
            if let Some(schedule_id) = task.repeat_schedule {
                let schedule = StoredRepeat::read(tx, schedule_id)?;
                let original = match schedule.schedule.based_on_date {
                    RepeatScheduleBasedOnDate::Due => task.due,
                    RepeatScheduleBasedOnDate::Deferred => task.deferred,
                }
                .ok_or(rusqlite::Error::InvalidQuery)?;
                {
                    if let Some(next) = schedule.next(original, at, false)? {
                        let position = task.sort_order + 1;
                        super::queries::query_shift_tasks(
                            &tx,
                            task.project_id,
                            task.parent_id,
                            position,
                        )?;
                        let successor = copy_tree(
                            &tx,
                            &task,
                            task.project_id,
                            task.parent_id,
                            position,
                            next - original,
                        )?;
                        tx.execute("UPDATE tasks SET previousOccurrence=(SELECT uuid FROM tasks WHERE uniqueId=?) WHERE uniqueId=?",params![current,successor])?;
                        if current == id {
                            result = Some(successor);
                        }
                    }
                }
            }
            if let Some(parent) = task.parent_id {
                let done:bool=tx.query_row("SELECT completeWithLast AND NOT EXISTS(SELECT 1 FROM tasks WHERE parentId=?1 AND status='Active') FROM tasks WHERE uniqueId=?1",[parent],|r|r.get(0))?;
                if done {
                    current = parent;
                    continue;
                }
            }
            if task.parent_id.is_none() && task.project_id != 1 {
                let done:bool=tx.query_row("SELECT completeWithLast AND NOT EXISTS(SELECT 1 FROM tasks WHERE projectId=?1 AND parentId IS NULL AND status='Active') FROM projects WHERE uniqueId=?1",[task.project_id],|r|r.get(0))?;
                if done {
                    finish_project_tx(&tx, task.project_id, Status::Completed, at)?;
                }
            }
            break;
        }

        Ok(result)
    }
}

fn copy_tree(
    tx: &Transaction,
    task: &FullTaskRecord,
    project: i64,
    parent: Option<i64>,
    position: i64,
    delta: TimeDelta,
) -> Result<i64> {
    let shifted = |d: Option<DateTime<Utc>>| {
        d.map(|v| {
            v.checked_add_signed(delta)
                .map(|v| v.to_rfc3339())
                .ok_or(rusqlite::Error::InvalidQuery)
        })
        .transpose()
    };
    let id=tx.query_row("INSERT INTO tasks(name,parentId,sortOrder,contextId,projectId,flagged,[deferred],due,repeatScheduleId,completionApproach,completeWithLast,notes) VALUES(?,?,?,?,?,?,?,?,?,?,?,?) RETURNING uniqueId",
    params![task.name,parent,position,task.context_id,project,task.flagged,shifted(task.deferred)?,shifted(task.due)?,task.repeat_schedule,task.completion_approach.to_string(),task.complete_with_last,task.notes],|r|r.get(0))?;
    tx.execute(
        "INSERT INTO task_tags(taskId, contextId) SELECT ?,contextId FROM task_tags WHERE taskId=?",
        params![id, task.unique_id],
    )?;
    let children = tx
        .prepare("SELECT * FROM tasks WHERE parentId=? ORDER BY sortOrder")?
        .query_map([task.unique_id], FullTaskRecord::from_row)?
        .collect::<Result<Vec<_>>>()?;
    for child in children {
        copy_tree(tx, &child, project, Some(id), child.sort_order, delta)?;
    }
    Ok(id)
}

#[derive(Default, serde::Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum TaskDateEdit {
    #[default]
    Keep,
    Clear,
    Set {
        local: String,
    },
}

#[derive(Clone, Copy, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub(crate) enum TaskDateField {
    Due,
    Deferred,
}

impl TaskDateField {
    fn label(self) -> &'static str {
        match self {
            Self::Due => "Due",
            Self::Deferred => "Deferred",
        }
    }

    pub(crate) fn parse_local(
        self,
        input: &str,
        zone: chrono_tz::Tz,
        at: DateTime<Utc>,
        preferences: &AppPreferences,
    ) -> std::result::Result<NaiveDateTime, String> {
        let invalid = || {
            format!(
                "Enter {} as YYYY-MM-DD HH:MM or try tomorrow at 4pm or next week.",
                self.label()
            )
        };
        let input = input.replace('@', " @ ").to_ascii_lowercase();
        let mut parts = input.split_whitespace();
        let word = parts.next().ok_or_else(invalid)?;
        let today = at.with_timezone(&zone).date_naive();
        let date = match word {
            "today" | "tonight" => today,
            "tomorrow" => today.checked_add_days(Days::new(1)).ok_or_else(invalid)?,
            "next" if parts.next() == Some("week") => today
                .checked_add_days(Days::new(
                    7 - u64::from(today.weekday().num_days_from_monday()),
                ))
                .ok_or_else(invalid)?,
            _ => NaiveDate::parse_from_str(word, "%Y-%m-%d").map_err(|_| invalid())?,
        };
        let time = match parts.next() {
            Some(marker) => {
                let clock = match marker {
                    "at" | "@" => parts.next().ok_or_else(invalid)?,
                    clock => clock,
                };
                parse_planner_time(clock, parts.next()).ok_or_else(invalid)?
            }
            None => {
                let minutes = match (word, self) {
                    ("tonight", _) => 20 * 60,
                    (_, Self::Due) => preferences.due_minutes,
                    (_, Self::Deferred) => preferences.deferred_minutes,
                };
                NaiveTime::from_num_seconds_from_midnight_opt(minutes * 60, 0)
                    .ok_or_else(invalid)?
            }
        };
        if parts.next().is_some() {
            return Err(invalid());
        }
        Ok(date.and_time(time))
    }
}

fn parse_planner_time(clock: &str, suffix: Option<&str>) -> Option<NaiveTime> {
    let (clock, period) = match suffix {
        Some(period @ ("am" | "pm")) => (clock, period),
        Some(_) => return None,
        None if let Some(clock) = clock.strip_suffix("am") => (clock, "am"),
        None if let Some(clock) = clock.strip_suffix("pm") => (clock, "pm"),
        None => return NaiveTime::parse_from_str(clock, "%H:%M").ok(),
    };
    let clock = if clock.contains(':') {
        clock.to_owned()
    } else {
        format!("{clock}:00")
    };
    NaiveTime::parse_from_str(&format!("{clock} {period}"), "%I:%M %p").ok()
}

impl TaskDateEdit {
    fn resolve(
        self,
        current: Option<DateTime<Utc>>,
        zone: chrono_tz::Tz,
        field: TaskDateField,
        at: DateTime<Utc>,
        preferences: &AppPreferences,
    ) -> std::result::Result<Option<DateTime<Utc>>, String> {
        use chrono::{LocalResult, TimeZone};
        match self {
            Self::Keep => Ok(current),
            Self::Clear => Ok(None),
            Self::Set { local } => {
                let time = field.parse_local(&local, zone, at, preferences)?;
                let field = field.label();
                match zone.from_local_datetime(&time) {
                    LocalResult::Single(value) => Ok(Some(value.to_utc())),
                    LocalResult::Ambiguous(..) => Err(format!(
                        "{field} occurs twice in {zone}. Choose another time."
                    )),
                    LocalResult::None => Err(format!(
                        "{field} does not exist in {zone}. Choose another time."
                    )),
                }
            }
        }
    }
}

#[cfg(test)]
mod date_input_tests {
    use super::{TaskDateEdit, TaskDateField};
    use chrono::{DateTime, Utc};

    #[test]
    fn shortcuts_use_the_editing_zone_and_field_defaults() {
        let db =
            crate::db::sqlite_db::Db::new(rusqlite::Connection::open_in_memory().unwrap()).unwrap();
        let preferences = &db.config().preferences;
        let at: DateTime<Utc> = "2026-12-11T02:00:00Z".parse().unwrap();
        let zone = chrono_tz::America::New_York;
        for (input, field, expected) in [
            (" Today ", TaskDateField::Due, "2026-12-10T21:30:00Z"),
            ("tomorrow", TaskDateField::Deferred, "2026-12-11T11:00:00Z"),
            ("tonight", TaskDateField::Deferred, "2026-12-11T01:00:00Z"),
            ("tomorrow 09:15", TaskDateField::Due, "2026-12-11T14:15:00Z"),
            ("2026-12-12", TaskDateField::Due, "2026-12-12T21:30:00Z"),
            ("next week", TaskDateField::Deferred, "2026-12-14T11:00:00Z"),
            (
                "Next Week at 4pm",
                TaskDateField::Due,
                "2026-12-14T21:00:00Z",
            ),
            (
                "tomorrow @ 4:30 PM",
                TaskDateField::Due,
                "2026-12-11T21:30:00Z",
            ),
            (
                "tomorrow@12am",
                TaskDateField::Deferred,
                "2026-12-11T05:00:00Z",
            ),
            (
                "tomorrow at 12pm",
                TaskDateField::Due,
                "2026-12-11T17:00:00Z",
            ),
        ] {
            let edit = TaskDateEdit::Set {
                local: input.into(),
            };
            assert_eq!(
                edit.resolve(None, zone, field, at, preferences).unwrap(),
                Some(expected.parse().unwrap()),
                "{input}"
            );
        }
        for input in [
            "2026-02-31",
            "tomorrow 25:00",
            "today extra text",
            "tomorrow at",
            "next week @ 16pm",
            "tomorrow @ 4pm 5pm",
        ] {
            assert!(
                TaskDateField::Due
                    .parse_local(input, zone, at, preferences)
                    .is_err()
            );
        }
    }
}

fn write_task_details(tx: &Transaction, task: &FullTaskRecord) -> Result<()> {
    tx.query_row(UPDATE_TASK_DETAILS,named_params!{
            ":task_id":task.unique_id,":name":task.name,":notes":task.notes,":context_id":task.context_id,
            ":flagged":task.flagged,":deferred":task.deferred.map(|d|d.to_rfc3339()),
            ":due":task.due.map(|d|d.to_rfc3339()),":repeat_schedule_id":task.repeat_schedule,
            ":completion_approach":task.completion_approach.to_string(),":complete_with_last":task.complete_with_last
        },|_|Ok(()))
}

type EditResult<T> = std::result::Result<T, Box<dyn std::error::Error>>;

fn edited_notes(current: Option<String>, edit: Option<&str>) -> Option<String> {
    match edit {
        Some(text) if text.trim().is_empty() => None,
        Some(text) => Some(text.to_owned()),
        None => current,
    }
}

fn find_or_create_tag(tx: &Transaction, name: &str) -> EditResult<i64> {
    let name = name.trim();
    if name.is_empty() {
        return Err("Enter a tag name.".into());
    }
    let ids = tx
        .prepare(
            "SELECT uniqueId FROM visible_contexts
             WHERE parentId IS NULL AND lower(name) = lower(?)
             ORDER BY uniqueId LIMIT 2",
        )?
        .query_map([name], |row| row.get::<_, i64>(0))?
        .collect::<Result<Vec<_>>>()?;
    match ids.as_slice() {
        [] => Ok(tx.query_row(
            CREATE_CONTEXT,
            named_params! {":name": name, ":parent_id": None::<i64>},
            |row| row.get(0),
        )?),
        [id] => Ok(*id),
        _ => Err(format!("Multiple tags named {name}. Choose one from the list.").into()),
    }
}

fn attach_task_tag(tx: &Transaction, task: i64, tag: i64) -> Result<()> {
    tx.execute(
        "INSERT INTO task_tags (taskId, contextId)
         SELECT ?1, ?2 WHERE NOT EXISTS (
             SELECT 1 FROM task_contexts WHERE taskId = ?1 AND contextId = ?2
         )",
        params![task, tag],
    )?;
    Ok(())
}

#[derive(Default, serde::Deserialize)]
pub(crate) struct TaskTagAdditions {
    #[serde(default)]
    add_tags: Vec<i64>,
    #[serde(default)]
    new_tags: Vec<String>,
}

impl TaskTagAdditions {
    fn is_empty(&self) -> bool {
        self.add_tags.is_empty() && self.new_tags.is_empty()
    }

    fn attach(&self, tx: &Transaction, task: i64) -> EditResult<()> {
        for &tag in &self.add_tags {
            attach_task_tag(tx, task, tag)?;
        }
        for name in &self.new_tags {
            let tag = find_or_create_tag(tx, name)?;
            attach_task_tag(tx, task, tag)?;
        }
        Ok(())
    }
}

fn active_task(conn: &rusqlite::Connection, id: uuid::Uuid) -> Result<FullTaskRecord> {
    conn.query_row(
        "SELECT * FROM tasks WHERE uuid=? AND status='Active'",
        [id.to_string()],
        FullTaskRecord::from_row,
    )
}

fn edited_dates(
    task: &FullTaskRecord,
    [due, deferred]: [TaskDateEdit; 2],
    zone: chrono_tz::Tz,
    at: DateTime<Utc>,
    preferences: &AppPreferences,
) -> EditResult<(Option<DateTime<Utc>>, Option<DateTime<Utc>>)> {
    Ok((
        due.resolve(task.due, zone, TaskDateField::Due, at, preferences)?,
        deferred.resolve(
            task.deferred,
            zone,
            TaskDateField::Deferred,
            at,
            preferences,
        )?,
    ))
}

enum RepeatChange {
    Keep(Option<StoredRepeat>),
    Remove,
    Replace(StoredRepeat),
}

fn edited_repeat(
    conn: &rusqlite::Connection,
    series: Option<i64>,
    edit: RepeatEdit,
    display_zone: chrono_tz::Tz,
    due: Option<DateTime<Utc>>,
    deferred: Option<DateTime<Utc>>,
) -> EditResult<RepeatChange> {
    if matches!(edit, RepeatEdit::Remove) {
        return Ok(RepeatChange::Remove);
    }
    let current = series.map(|id| StoredRepeat::read(conn, id)).transpose()?;
    if let RepeatEdit::Set { settings } = edit {
        let zone = match &current {
            Some(existing) => existing.zone_name().parse().unwrap_or(display_zone),
            None => display_zone,
        };
        return Ok(RepeatChange::Replace(StoredRepeat::build(
            &settings, zone, due, deferred,
        )?));
    }
    if let Some(existing) = &current {
        existing.anchor(due, deferred).map_err(|_| {
            format!(
                "This repeat rule requires the {} date.",
                existing.schedule.based_on_date.to_string().to_lowercase()
            )
        })?;
    }
    Ok(RepeatChange::Keep(current))
}

impl Db {
    pub fn update_task_details(&mut self, task: &FullTaskRecord) -> Result<()> {
        let tx = super::journal::Write::begin(&mut self.conn)?;
        write_task_details(&tx, task)?;
        tx.commit()
    }

    pub fn edit_task(
        &mut self,
        id: uuid::Uuid,
        name: &str,
        due: TaskDateEdit,
        deferred: TaskDateEdit,
    ) -> std::result::Result<(), Box<dyn std::error::Error>> {
        self.edit_task_with_repeat(
            id,
            name,
            [due, deferred],
            self.config().time_zone,
            RepeatEdit::Keep,
        )
    }

    pub fn edit_task_with_repeat(
        &mut self,
        id: uuid::Uuid,
        name: &str,
        dates: [TaskDateEdit; 2],
        zone: chrono_tz::Tz,
        repeat: RepeatEdit,
    ) -> std::result::Result<(), Box<dyn std::error::Error>> {
        self.edit_outline_task(id, name, dates, zone, repeat, None)
    }

    pub fn task_tags(&self, task: i64) -> Result<Vec<i64>> {
        self.conn
            .prepare("SELECT contextId FROM task_contexts JOIN visible_contexts ON uniqueId=contextId WHERE taskId=? ORDER BY contextId")?
            .query_map([task], |r| r.get(0))?
            .collect()
    }

    pub fn add_task_tag(&mut self, id: uuid::Uuid, name: &str) -> EditResult<()> {
        let tx = super::journal::Write::begin(&mut self.conn)?;
        let task = active_task(&tx, id)?;
        let tag = find_or_create_tag(&tx, name)?;
        attach_task_tag(&tx, task.unique_id, tag)?;
        tx.commit()?;
        Ok(())
    }

    pub fn edit_outline_task(
        &mut self,
        id: uuid::Uuid,
        name: &str,
        dates: [TaskDateEdit; 2],
        zone: chrono_tz::Tz,
        repeat: RepeatEdit,
        completion: Option<CompletionSettings>,
    ) -> EditResult<()> {
        self.edit_tagged_task(id, name, dates, zone, repeat, completion, None)
    }

    pub fn edit_tagged_task(
        &mut self,
        id: uuid::Uuid,
        name: &str,
        dates: [TaskDateEdit; 2],
        zone: chrono_tz::Tz,
        repeat: RepeatEdit,
        completion: Option<CompletionSettings>,
        tags: Option<Vec<i64>>,
    ) -> EditResult<()> {
        self.edit_tagged_task_with_notes(
            id,
            name,
            dates,
            zone,
            repeat,
            completion,
            tags,
            None,
            &TaskTagAdditions::default(),
        )
    }

    pub(crate) fn edit_tagged_task_with_notes(
        &mut self,
        id: uuid::Uuid,
        name: &str,
        dates: [TaskDateEdit; 2],
        zone: chrono_tz::Tz,
        repeat: RepeatEdit,
        completion: Option<CompletionSettings>,
        tags: Option<Vec<i64>>,
        notes: Option<&str>,
        added_tags: &TaskTagAdditions,
    ) -> EditResult<()> {
        let name = name.trim();
        if name.is_empty() {
            return Err("Enter a task name.".into());
        }
        let preferences = &self.app_config.preferences;
        let tx = super::journal::Write::begin(&mut self.conn)?;
        let mut task = active_task(&tx, id)?;
        let notes = edited_notes(task.notes.clone(), notes);
        let previous = (
            task.name.clone(),
            task.due,
            task.deferred,
            task.repeat_schedule,
        );
        let (due, deferred) = edited_dates(&task, dates, zone, Utc::now(), preferences)?;
        let change = edited_repeat(&tx, task.repeat_schedule, repeat, zone, due, deferred)?;
        task.repeat_schedule = match change {
            RepeatChange::Keep(_) => task.repeat_schedule,
            RepeatChange::Remove => None,
            RepeatChange::Replace(schedule) => Some(schedule.insert(&tx)?),
        };
        let mut completion_changed = false;
        if let Some(completion) = completion {
            completion_changed = completion.approach != task.completion_approach
                || completion.complete_with_last != task.complete_with_last;
            task.completion_approach = completion.approach;
            task.complete_with_last = completion.complete_with_last;
        }
        if previous == (name.to_owned(), due, deferred, task.repeat_schedule)
            && !completion_changed
            && tags.is_none()
            && added_tags.is_empty()
            && task.notes == notes
        {
            return Ok(());
        }
        if let Some(tags) = tags {
            task.context_id = None;
            let existing = tx
                .prepare("SELECT contextId FROM task_tags WHERE taskId=?")?
                .query_map([task.unique_id], |row| row.get::<_, i64>(0))?
                .collect::<Result<Vec<_>>>()?;
            for tag in existing.iter().filter(|tag| !tags.contains(tag)) {
                tx.execute(
                    "DELETE FROM task_tags WHERE taskId=? AND contextId=?",
                    params![task.unique_id, tag],
                )?;
            }
            for tag in tags.iter().filter(|tag| !existing.contains(tag)) {
                tx.execute(
                    "INSERT INTO task_tags(taskId,contextId) VALUES(?,?)",
                    params![task.unique_id, tag],
                )?;
            }
        }
        added_tags.attach(&tx, task.unique_id)?;
        task.name = name.into();
        task.notes = notes;
        task.due = due;
        task.deferred = deferred;
        write_task_details(&tx, &task)?;
        tx.commit()?;
        Ok(())
    }

    pub fn preview_task_repeat(
        &self,
        id: uuid::Uuid,
        dates: [TaskDateEdit; 2],
        zone: chrono_tz::Tz,
        repeat: RepeatEdit,
        at: DateTime<Utc>,
    ) -> EditResult<Option<[Option<DateTime<Utc>>; 2]>> {
        let task = active_task(&self.conn, id)?;
        let (due, deferred) = edited_dates(&task, dates, zone, at, &self.config().preferences)?;
        self.preview_dates(task.repeat_schedule, repeat, zone, due, deferred, at)
    }

    pub fn preview_project_repeat(
        &self,
        id: i64,
        [due, deferred]: [TaskDateEdit; 2],
        zone: chrono_tz::Tz,
        repeat: RepeatEdit,
        at: DateTime<Utc>,
    ) -> EditResult<Option<[Option<DateTime<Utc>>; 2]>> {
        let project = self.get_project(id)?;
        let preferences = &self.config().preferences;
        self.preview_dates(
            project.repeat_schedule_id,
            repeat,
            zone,
            due.resolve(project.due, zone, TaskDateField::Due, at, preferences)?,
            deferred.resolve(
                project.deferred,
                zone,
                TaskDateField::Deferred,
                at,
                preferences,
            )?,
            at,
        )
    }
    fn preview_dates(
        &self,
        series: Option<i64>,
        repeat: RepeatEdit,
        zone: chrono_tz::Tz,
        due: Option<DateTime<Utc>>,
        deferred: Option<DateTime<Utc>>,
        at: DateTime<Utc>,
    ) -> EditResult<Option<[Option<DateTime<Utc>>; 2]>> {
        let schedule = match edited_repeat(&self.conn, series, repeat, zone, due, deferred)? {
            RepeatChange::Keep(Some(schedule)) | RepeatChange::Replace(schedule) => schedule,
            RepeatChange::Remove | RepeatChange::Keep(None) => return Ok(None),
        };
        let anchor = schedule.anchor(due, deferred)?;
        let Some(next) = schedule.next(anchor, at, true)? else {
            return Ok(None);
        };
        let shift = |date: Option<DateTime<Utc>>| {
            date.map(|date| {
                date.checked_add_signed(next - anchor)
                    .ok_or("The next date is out of range.")
            })
            .transpose()
        };
        Ok(Some([shift(due)?, shift(deferred)?]))
    }

    pub fn rename_context(&mut self, id: i64, name: &str) -> Result<()> {
        let tx = super::journal::Write::begin(&mut self.conn)?;
        tx.query_row(
            RENAME_CONTEXT,
            named_params! {":context_id":id,":name":name},
            |_| Ok(()),
        )?;
        tx.commit()
    }
    pub fn quick_entry(
        &mut self,
        name: &str,
        project: i64,
        tags: Vec<i64>,
        [due, deferred]: [TaskDateEdit; 2],
        zone: chrono_tz::Tz,
    ) -> EditResult<i64> {
        self.quick_entry_with_tags(name, project, tags, Vec::new(), [due, deferred], zone)
    }

    pub fn quick_entry_with_tags(
        &mut self,
        name: &str,
        project: i64,
        tags: Vec<i64>,
        new_tags: Vec<String>,
        dates: [TaskDateEdit; 2],
        zone: chrono_tz::Tz,
    ) -> EditResult<i64> {
        self.quick_entry_with_details(name, project, tags, new_tags, dates, zone, None)
    }

    pub(crate) fn quick_entry_with_details(
        &mut self,
        name: &str,
        project: i64,
        tags: Vec<i64>,
        new_tags: Vec<String>,
        [due, deferred]: [TaskDateEdit; 2],
        zone: chrono_tz::Tz,
        notes: Option<&str>,
    ) -> EditResult<i64> {
        let name = name.trim();
        if name.is_empty() {
            return Err("Enter a task name.".into());
        }
        let default = self.config().default_complete_with_last;
        let preferences = &self.config().preferences;
        let at = Utc::now();
        let due = due.resolve(None, zone, TaskDateField::Due, at, preferences)?;
        let deferred = deferred.resolve(None, zone, TaskDateField::Deferred, at, preferences)?;
        let tx = super::journal::Write::begin(&mut self.conn)?;
        tx.query_row(
            "SELECT 1 FROM projects WHERE uniqueId=? AND status='Active'",
            [project],
            |_| Ok(()),
        )?;
        let id = Self::capture_tx(&tx, project, None, name, due, default)?;
        let notes = edited_notes(None, notes);
        if deferred.is_some() || notes.is_some() {
            tx.execute(
                "UPDATE tasks SET [deferred]=?, notes=? WHERE uniqueId=?",
                params![deferred.map(|date| date.to_rfc3339()), notes, id],
            )?;
        }
        let mut tags: std::collections::BTreeSet<_> = tags.into_iter().collect();
        for name in new_tags {
            tags.insert(find_or_create_tag(&tx, &name)?);
        }
        for tag in tags {
            tx.execute(
                "INSERT INTO task_tags(taskId,contextId) VALUES (?,?)",
                params![id, tag],
            )?;
        }
        tx.commit()?;
        Ok(id)
    }

    pub fn delete_context(&mut self, id: i64) -> Result<()> {
        let tx = super::journal::Write::begin(&mut self.conn)?;
        tx.query_row(DELETE_UNUSED_CONTEXT, [id], |_| Ok(()))?;
        tx.commit()
    }
}

impl Db {
    pub fn complete_project(&mut self, id: i64, at: DateTime<Utc>) -> Result<()> {
        let tx = super::journal::Write::begin(&mut self.conn)?;
        tx.query_row(
            "SELECT 1 FROM projects WHERE uniqueId=? AND uniqueId<>1 AND status='Active'",
            [id],
            |_| Ok(()),
        )?;
        finish_project_tx(&tx, id, Status::Completed, at)?;
        tx.execute(
            "UPDATE tasks SET status='Completed' WHERE projectId=? AND status='Active'",
            [id],
        )?;
        tx.commit()
    }

    pub fn edit_project(
        &mut self,
        id: i64,
        name: &str,
        dates: [TaskDateEdit; 2],
        zone: chrono_tz::Tz,
        settings: CompletionSettings,
        repeat: RepeatEdit,
    ) -> EditResult<()> {
        self.edit_project_with_notes(id, name, dates, zone, settings, repeat, None)
    }

    pub(crate) fn edit_project_with_notes(
        &mut self,
        id: i64,
        name: &str,
        [due, deferred]: [TaskDateEdit; 2],
        zone: chrono_tz::Tz,
        settings: CompletionSettings,
        repeat: RepeatEdit,
        notes: Option<&str>,
    ) -> EditResult<()> {
        let name = name.trim();
        if name.is_empty() {
            return Err("Enter a project name.".into());
        }
        let preferences = &self.app_config.preferences;
        let tx = super::journal::Write::begin(&mut self.conn)?;
        let (old_due, old_deferred, old_notes) = tx.query_row(
            "SELECT due, [deferred], notes FROM projects WHERE uniqueId=? AND uniqueId<>1 AND status='Active'",
            [id],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
        )?;
        let notes = edited_notes(old_notes, notes);
        let parse = |s: Option<String>| s.map(|s| s.parse::<DateTime<Utc>>()).transpose();
        let at = Utc::now();
        let due = due.resolve(parse(old_due)?, zone, TaskDateField::Due, at, preferences)?;
        let deferred = deferred.resolve(
            parse(old_deferred)?,
            zone,
            TaskDateField::Deferred,
            at,
            preferences,
        )?;
        let series = tx.query_row(
            "SELECT repeatScheduleId FROM projects WHERE uniqueId=?",
            [id],
            |r| r.get(0),
        )?;
        let series = match edited_repeat(&tx, series, repeat, zone, due, deferred)? {
            RepeatChange::Keep(_) => series,
            RepeatChange::Remove => None,
            RepeatChange::Replace(schedule) => Some(schedule.insert(&tx)?),
        };
        tx.execute("UPDATE projects SET name=?,due=?,[deferred]=?,completionApproach=?,completeWithLast=?,repeatScheduleId=?,notes=? WHERE uniqueId=?",
            params![name,due.map(|v|v.to_rfc3339()),deferred.map(|v|v.to_rfc3339()),settings.approach.to_string(),settings.complete_with_last,series,notes,id])?;
        tx.commit()?;
        Ok(())
    }

    pub fn finish_project(
        &mut self,
        id: i64,
        status: Status,
        at: DateTime<Utc>,
    ) -> Result<Option<i64>> {
        let tx = super::journal::Write::begin(&mut self.conn)?;
        let result = finish_project_tx(&tx, id, status, at)?;
        tx.commit()?;
        Ok(result)
    }
}
fn finish_project_tx(
    tx: &Transaction,
    id: i64,
    status: Status,
    at: DateTime<Utc>,
) -> Result<Option<i64>> {
    if id == 1 || matches!(status, Status::Active) {
        return Err(rusqlite::Error::InvalidQuery);
    }
    if tx.execute(
        "UPDATE projects SET status=? WHERE uniqueId=? AND status='Active'",
        params![status.to_string(), id],
    )? == 0
    {
        return Ok(None);
    }
    let (series, due, deferred): (Option<i64>, Option<String>, Option<String>) = tx.query_row(
        "SELECT repeatScheduleId,due,[deferred] FROM projects WHERE uniqueId=?",
        [id],
        |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
    )?;
    let Some(series) = series else {
        return Ok(None);
    };
    let schedule = StoredRepeat::read(tx, series)?;
    let parse = |s: Option<String>| {
        s.map(|v| {
            DateTime::parse_from_rfc3339(&v)
                .map(|d| d.to_utc())
                .map_err(|_| rusqlite::Error::InvalidQuery)
        })
        .transpose()
    };
    let due = parse(due)?;
    let deferred = parse(deferred)?;
    let original = match schedule.schedule.based_on_date {
        RepeatScheduleBasedOnDate::Due => due,
        RepeatScheduleBasedOnDate::Deferred => deferred,
    }
    .ok_or(rusqlite::Error::InvalidQuery)?;
    let Some(next) = schedule.next(original, at, false)? else {
        return Ok(None);
    };
    let delta = next - original;
    let shift = |dt: Option<DateTime<Utc>>| {
        dt.map(|v| {
            v.checked_add_signed(delta)
                .map(|v| v.to_rfc3339())
                .ok_or(rusqlite::Error::InvalidQuery)
        })
        .transpose()
    };
    let successor=tx.query_row("INSERT INTO projects(name,contextId,flagged,[deferred],due,repeatScheduleId,completionApproach,completeWithLast,notes) SELECT name,contextId,flagged,?,?,repeatScheduleId,completionApproach,completeWithLast,notes FROM projects WHERE uniqueId=? RETURNING uniqueId",params![shift(deferred)?,shift(due)?,id],|r|r.get(0))?;
    let (parent, position): (Option<i64>, i64) = tx.query_row(
        "SELECT parentFolderId,sortOrder+1 FROM sidebar_items WHERE projectId=?",
        [id],
        |r| Ok((r.get(0)?, r.get(1)?)),
    )?;
    tx.execute("UPDATE projects SET previousOccurrence=(SELECT uuid FROM projects WHERE uniqueId=?) WHERE uniqueId=?",params![id,successor])?;
    super::sidebar::insert_sidebar(tx, parent, position, None, Some(successor))?;
    tx.execute(
        "INSERT INTO project_reviews(projectId,intervalDays,lastReviewed,nextReview)
         SELECT ?1,intervalDays,lastReviewed,nextReview FROM project_reviews WHERE projectId=?2",
        params![successor, id],
    )?;
    let roots = tx
        .prepare("SELECT * FROM tasks WHERE projectId=? AND parentId IS NULL ORDER BY sortOrder")?
        .query_map([id], FullTaskRecord::from_row)?
        .collect::<Result<Vec<_>>>()?;
    for root in roots {
        copy_tree(tx, &root, successor, None, root.sort_order, delta)?;
    }
    Ok(Some(successor))
}

#[derive(serde::Serialize, serde::Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum WatchEdit {
    Capture { name: String },
    Complete { task: uuid::Uuid, at: DateTime<Utc> },
}
fn completion_task_id(conn: &rusqlite::Connection, uuid: uuid::Uuid) -> Result<i64> {
    conn.query_row(
        "SELECT uniqueId FROM tasks WHERE uuid=?",
        [uuid.to_string()],
        |r| r.get(0),
    )
}

impl Db {
    pub fn complete_uuid(&mut self, uuid: uuid::Uuid, at: DateTime<Utc>) -> Result<Option<i64>> {
        let tx = super::journal::Write::begin(&mut self.conn)?;
        let id = completion_task_id(&tx, uuid)?;
        let result = Self::finish_tx(&tx, id, Status::Completed, at)?;
        tx.commit()?;
        Ok(result)
    }

    pub fn complete_outline_task(
        &mut self,
        uuid: uuid::Uuid,
        at: DateTime<Utc>,
    ) -> EditResult<Option<i64>> {
        self.finish_outline_task(uuid, Status::Completed, at)
    }

    pub fn drop_outline_task(
        &mut self,
        uuid: uuid::Uuid,
        at: DateTime<Utc>,
    ) -> EditResult<Option<i64>> {
        self.finish_outline_task(uuid, Status::Dropped, at)
    }

    fn finish_outline_task(
        &mut self,
        uuid: uuid::Uuid,
        status: Status,
        at: DateTime<Utc>,
    ) -> EditResult<Option<i64>> {
        let tx = super::journal::Write::begin(&mut self.conn)?;
        let id = completion_task_id(&tx, uuid)?;
        if matches!(status, Status::Completed)
            && tx.query_row(
                "SELECT EXISTS(SELECT 1 FROM tasks WHERE parentId=? AND status='Active')",
                [id],
                |row| row.get::<_, bool>(0),
            )?
        {
            return Err("Finish this task’s subtasks first.".into());
        }
        if matches!(status, Status::Dropped) {
            tx.execute(DROP_ACTIVE_SUBTASKS, named_params! {":task_id":id})?;
        }
        let result = Self::finish_tx(&tx, id, status, at)?;
        tx.commit()?;
        Ok(result)
    }
    pub fn watch_inbox(&self) -> Result<Vec<(String, String)>> {
        self.conn.prepare("SELECT uuid,name FROM tasks WHERE projectId=1 AND parentId IS NULL AND status='Active' ORDER BY sortOrder")?.query_map([],|r|Ok((r.get(0)?,r.get(1)?)))?.collect()
    }
    pub fn watch_edit(&mut self, id: uuid::Uuid, edit: WatchEdit) -> Result<()> {
        use rusqlite::OptionalExtension;
        let default = self.config().default_complete_with_last;
        let tx = super::journal::Write::begin(&mut self.conn)?;
        let id = id.to_string();
        let payload = serde_json::to_string(&edit).map_err(|_| rusqlite::Error::InvalidQuery)?;
        let previous: Option<String> = tx
            .query_row(
                "SELECT payload FROM watch_receipts WHERE actionId=?",
                [&id],
                |r| r.get(0),
            )
            .optional()?;
        if let Some(previous) = previous {
            return if payload == previous {
                Ok(())
            } else {
                Err(rusqlite::Error::InvalidQuery)
            };
        }
        match edit {
            WatchEdit::Capture { name } => {
                Self::capture_tx(&tx, 1, None, &name, None, default)?;
            }
            WatchEdit::Complete { task, at } => {
                let id = completion_task_id(&tx, task)?;
                Self::finish_tx(&tx, id, Status::Completed, at)?;
            }
        }
        tx.execute(
            "INSERT INTO watch_receipts VALUES(?,?)",
            params![id, payload],
        )?;
        tx.commit()
    }
}
