use chrono::{DateTime, Utc};
use rusqlite::Row;
use std::rc::Rc;

use super::shared::{CompletionApproach, Status};
use crate::DbInt;
use crate::db::FromRow;
use crate::db::datetime::CompletableDateTime;
use crate::types::repeat_schedule::RepeatSchedule;

/// Task record without the uid
#[derive(Debug)]
pub struct CreateTaskRecord {
    pub name: String,
    pub parent_id: Option<DbInt>,
    pub sort_order: DbInt,
    pub status: Status,
    pub context_id: Option<DbInt>,
    pub project_id: DbInt,
    pub flagged: bool,
    pub deferred: Option<CompletableDateTime>,
    pub due: Option<CompletableDateTime>,
    pub repeat_schedule: Option<Rc<RepeatSchedule>>,
    pub completion_approach: CompletionApproach,
    pub complete_with_last: bool,
}
#[derive(Debug)]
pub struct FullTaskRecord {
    pub uuid: String,
    pub unique_id: DbInt,
    pub name: String,
    pub notes: Option<String>,
    pub parent_id: Option<DbInt>,
    pub sort_order: DbInt,
    pub status: Status,
    pub created: DateTime<Utc>,
    pub modified: DateTime<Utc>,
    pub context_id: Option<DbInt>,
    pub project_id: DbInt,
    pub flagged: bool,
    pub deferred: Option<CompletableDateTime>,
    pub due: Option<CompletableDateTime>,
    pub repeat_schedule: Option<DbInt>,
    pub completion_approach: CompletionApproach,
    pub complete_with_last: bool,
}

impl FromRow for FullTaskRecord {
    fn from_row(row: &Row<'_>) -> rusqlite::Result<Self> {
        Ok(Self {
            uuid: row.get("uuid")?,
            unique_id: row.get("uniqueId")?,
            name: row.get("name")?,
            notes: row.get("notes")?,
            parent_id: row.get("parentId")?,
            sort_order: row.get("sortOrder")?,
            status: row_to_status(&row)?,
            created: required_date(&row, "created")?,
            modified: required_date(&row, "modified")?,
            context_id: row.get("contextId")?,
            project_id: row.get("projectId")?,
            flagged: row.get("flagged")?,
            deferred: optional_date(&row, "deferred")?,
            due: optional_date(&row, "due")?,
            repeat_schedule: row.get("repeatScheduleId")?,
            completion_approach: row_to_completion_approach(&row)?,
            complete_with_last: row.get("completeWithLast")?,
        })
    }
}

fn row_to_completion_approach(row: &Row<'_>) -> rusqlite::Result<CompletionApproach> {
    let column = "completionApproach";
    let index = row.as_ref().column_index(column)?;
    row.get::<_, String>("completionApproach")?
        .parse::<CompletionApproach>()
        .map_err(|e| {
            rusqlite::Error::FromSqlConversionFailure(
                index,
                rusqlite::types::Type::Text,
                Box::new(std::io::Error::other(e.to_string())),
            )
        })
}

fn row_to_status(row: &Row<'_>) -> rusqlite::Result<Status> {
    let column = "status";
    let index = row.as_ref().column_index(column)?;
    let status_string: String = row.get(column)?;
    status_string.parse::<Status>().map_err(|e| {
        rusqlite::Error::FromSqlConversionFailure(
            index,
            rusqlite::types::Type::Text,
            Box::new(std::io::Error::other(e.to_string())),
        )
    })
}

pub(crate) fn optional_date(
    row: &Row<'_>,
    column: &str,
) -> rusqlite::Result<Option<CompletableDateTime>> {
    let index = row.as_ref().column_index(column)?;
    row.get::<_, Option<String>>(index)?
        .map(|s| {
            DateTime::parse_from_rfc3339(&s)
                .map(|dt| dt.to_utc())
                .map_err(|e| {
                    rusqlite::Error::FromSqlConversionFailure(
                        index,
                        rusqlite::types::Type::Text,
                        Box::new(e),
                    )
                })
        })
        .transpose()
}

fn required_date(row: &Row<'_>, column: &str) -> rusqlite::Result<CompletableDateTime> {
    optional_date(row, column)?.ok_or_else(|| {
        rusqlite::Error::InvalidColumnType(
            row.as_ref().column_index(column).unwrap_or(0),
            column.into(),
            rusqlite::types::Type::Null,
        )
    })
}
