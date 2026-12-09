use super::{FromRow, raw_queries::*, sqlite_db::Db};
use crate::types::{
    completable::{shared::Status, task::FullTaskRecord},
    repeat_schedule::{RepeatSchedule, RepeatScheduleBasedOnDate, RepeatScheduleMode},
};
use chrono::{DateTime, TimeDelta, Utc};
use rusqlite::{Result, Transaction, named_params, params};

impl Db {
    pub fn available_tasks(&self, at: DateTime<Utc>) -> Result<Vec<FullTaskRecord>> {
        self.conn
            .prepare(AVAILABLE_TASKS)?
            .query_map([at.to_rfc3339()], FullTaskRecord::from_row)?
            .collect()
    }
    pub fn task_history(&self) -> Result<Vec<FullTaskRecord>> {
        self.conn.prepare("SELECT * FROM tasks WHERE status IN ('Completed','Dropped') ORDER BY modified DESC,uniqueId DESC")?.query_map([],FullTaskRecord::from_row)?.collect()
    }
    pub fn list_tasks(&self, project: i64, parent: Option<i64>) -> Result<Vec<FullTaskRecord>> {
        self.conn
            .prepare("SELECT * FROM tasks WHERE projectId=? AND parentId IS ? ORDER BY sortOrder")?
            .query_map(params![project, parent], FullTaskRecord::from_row)?
            .collect()
    }
    pub fn delete_leaf_task(&mut self, id: i64) -> Result<()> {
        let tx = super::journal::Write::begin(&mut self.conn)?;
        let (project, parent, position): (i64, Option<i64>, i64) =
            tx.query_row(DELETE_LEAF_TASK, [id], |r| {
                Ok((r.get(1)?, r.get(2)?, r.get(3)?))
            })?;
        tx.execute(CLOSE_TASK_GAP,named_params!{":project_id":project,":parent_id":parent,":deleted_sort_order":position})?;
        tx.commit()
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
                let schedule =
                    tx.query_row(GET_REPEAT_SCHEDULE, [schedule_id], RepeatSchedule::from_row)?;
                let original = match schedule.based_on_date {
                    RepeatScheduleBasedOnDate::Due => task.due,
                    RepeatScheduleBasedOnDate::Deferred => task.deferred,
                }
                .ok_or(rusqlite::Error::InvalidQuery)?;
                {
                    if let Some(next) = next_date(&tx, schedule, schedule_id, original, at)? {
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
    let id=tx.query_row("INSERT INTO tasks(name,parentId,sortOrder,contextId,projectId,flagged,[deferred],due,repeatScheduleId,completionApproach,completeWithLast) VALUES(?,?,?,?,?,?,?,?,?,?,?) RETURNING uniqueId",
    params![task.name,parent,position,task.context_id,project,task.flagged,shifted(task.deferred)?,shifted(task.due)?,task.repeat_schedule,task.completion_approach.to_string(),task.complete_with_last],|r|r.get(0))?;
    let children = tx
        .prepare("SELECT * FROM tasks WHERE parentId=? ORDER BY sortOrder")?
        .query_map([task.unique_id], FullTaskRecord::from_row)?
        .collect::<Result<Vec<_>>>()?;
    for child in children {
        copy_tree(tx, &child, project, Some(id), child.sort_order, delta)?;
    }
    Ok(id)
}

impl Db {
    pub fn update_task_details(&mut self, task: &FullTaskRecord) -> Result<()> {
        let tx = super::journal::Write::begin(&mut self.conn)?;
        tx.query_row(UPDATE_TASK_DETAILS,named_params!{
            ":task_id":task.unique_id,":name":task.name,":context_id":task.context_id,
            ":flagged":task.flagged,":deferred":task.deferred.map(|d|d.to_rfc3339()),
            ":due":task.due.map(|d|d.to_rfc3339()),":repeat_schedule_id":task.repeat_schedule,
            ":completion_approach":task.completion_approach.to_string(),":complete_with_last":task.complete_with_last
        },|_|Ok(()))?;
        tx.commit()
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
    pub fn delete_context(&mut self, id: i64) -> Result<()> {
        let tx = super::journal::Write::begin(&mut self.conn)?;
        tx.query_row(DELETE_UNUSED_CONTEXT, [id], |_| Ok(()))?;
        tx.commit()
    }
}

fn next_date(
    tx: &Transaction,
    mut schedule: RepeatSchedule,
    schedule_id: i64,
    original: DateTime<Utc>,
    at: DateTime<Utc>,
) -> Result<Option<DateTime<Utc>>> {
    if schedule
        .remaining_completions
        .as_ref()
        .is_some_and(|n| n.get() == 0)
    {
        return Ok(None);
    }
    let cutoff = match schedule.schedule_mode {
        RepeatScheduleMode::Regularly => original,
        RepeatScheduleMode::FromCompletion => {
            use rrule::RRuleSet;
            let local = at.with_timezone(&schedule.rrule_set.get_dt_start().timezone());
            let stored = schedule.rrule_set.to_string();
            let (_, rules) = stored
                .split_once('\n')
                .ok_or(rusqlite::Error::InvalidQuery)?;
            let revised = format!("{}\n{}", RRuleSet::new(local).to_string().trim_end(), rules);
            schedule.rrule_set = revised.parse().map_err(|_| rusqlite::Error::InvalidQuery)?;
            tx.query_row(
                UPDATE_REPEAT_RULE_SET,
                named_params! {":schedule_id":schedule_id,":rrule_set":revised},
                |_| Ok(()),
            )?;
            at
        }
    };
    Ok(schedule.next_after(&cutoff))
}

impl Db {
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
    let schedule = tx.query_row(GET_REPEAT_SCHEDULE, [series], RepeatSchedule::from_row)?;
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
    let original = match schedule.based_on_date {
        RepeatScheduleBasedOnDate::Due => due,
        RepeatScheduleBasedOnDate::Deferred => deferred,
    }
    .ok_or(rusqlite::Error::InvalidQuery)?;
    let Some(next) = next_date(tx, schedule, series, original, at)? else {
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
    let successor=tx.query_row("INSERT INTO projects(name,contextId,flagged,[deferred],due,repeatScheduleId,completionApproach,completeWithLast) SELECT name,contextId,flagged,?,?,repeatScheduleId,completionApproach,completeWithLast FROM projects WHERE uniqueId=? RETURNING uniqueId",params![shift(deferred)?,shift(due)?,id],|r|r.get(0))?;
    let (parent, position): (Option<i64>, i64) = tx.query_row(
        "SELECT parentFolderId,sortOrder+1 FROM sidebar_items WHERE projectId=?",
        [id],
        |r| Ok((r.get(0)?, r.get(1)?)),
    )?;
    tx.execute("UPDATE projects SET previousOccurrence=(SELECT uuid FROM projects WHERE uniqueId=?) WHERE uniqueId=?",params![id,successor])?;
    super::sidebar::insert_sidebar(tx, parent, position, None, Some(successor))?;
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
impl Db {
    pub fn complete_uuid(&mut self, uuid: uuid::Uuid, at: DateTime<Utc>) -> Result<Option<i64>> {
        let tx = super::journal::Write::begin(&mut self.conn)?;
        let id = tx.query_row(
            "SELECT uniqueId FROM tasks WHERE uuid=?",
            [uuid.to_string()],
            |r| r.get(0),
        )?;
        let result = Self::finish_tx(&tx, id, Status::Completed, at)?;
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
                Self::capture_tx(&tx, 1, &name, None, default)?;
            }
            WatchEdit::Complete { task, at } => {
                let id = tx.query_row(
                    "SELECT uniqueId FROM tasks WHERE uuid=?",
                    [task.to_string()],
                    |r| r.get(0),
                )?;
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
