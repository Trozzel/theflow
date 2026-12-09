use crate::db::raw_queries::*;
use rusqlite::{Transaction, named_params};
use tracing;

use crate::DbInt;
use crate::types::completable::task::CreateTaskRecord;
use crate::types::repeat_schedule::RepeatSchedule;

#[tracing::instrument(level = "info", fields(?tx, ?repeat_schedule_record))]
pub fn query_create_repeat_schedule(
    tx: &Transaction,
    repeat_schedule_record: &RepeatSchedule,
) -> rusqlite::Result<DbInt> {
    let rrule_set = repeat_schedule_record.rrule_set.clone();
    let RepeatSchedule {
        schedule_mode,
        based_on_date,
        remaining_completions,
        ..
    } = repeat_schedule_record;

    let schedule_id = tx.query_row(
        CREATE_REPEAT_SCHEDULE,
        named_params! {
            ":rrule_set": rrule_set.to_string(),
            ":schedule_mode": schedule_mode.to_string(),
            ":based_on_date": based_on_date.to_string(),
            ":remaining_completions": remaining_completions.as_ref().map(|cell| cell.get()),
        },
        |row| row.get::<_, i64>(0),
    )?;

    Ok(schedule_id)
}

/// Shift the sort order of tasks in a project and parent task to make room for a new task at
/// the specified sort order. This function should be called within a transaction to ensure
/// atomicity.
pub(super) fn query_shift_tasks(
    tx: &Transaction,
    project_id: DbInt,
    parent_id: Option<DbInt>,
    sort_order: DbInt,
) -> rusqlite::Result<usize> {
    tx.execute(
        SHIFT_TASKS_FOR_INSERT,
        named_params! {
            ":project_id": project_id,
            ":parent_id": parent_id,
            ":sort_order": sort_order,
        },
    )
}

/// Creates a new task that is not generated from a repeat schedule
/// Returns (task uid, Option(repeat schedule uid))
#[tracing::instrument(level = "info", fields(tx, task_create_record))]
pub fn query_create_task(
    tx: &Transaction,
    task_create_record: &CreateTaskRecord,
) -> rusqlite::Result<DbInt> {
    let CreateTaskRecord {
        name,
        project_id,
        flagged,
        parent_id,
        context_id,
        sort_order,
        deferred,
        due,
        completion_approach,
        complete_with_last,
        ..
    } = task_create_record;

    tx.query_row(
        CREATE_TASK,
        named_params! {
            ":name": name.clone(),
            ":project_id": project_id,
            ":parent_id": parent_id,
            ":context_id": context_id,
            ":sort_order": sort_order,
            ":flagged": flagged.clone() as i64,
            ":deferred": deferred.map(|d| d.to_rfc3339()),
            ":repeat_schedule_id": Option::<i64>::None,
            ":due": due.map(|d| d.to_rfc3339()),
            ":completion_approach": completion_approach.to_string(),
            ":complete_with_last": complete_with_last.clone() as i32
        },
        |row| row.get("uniqueId"),
    )
}
