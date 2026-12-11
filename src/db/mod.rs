pub mod app_config;
pub(crate) mod datetime;
pub(crate) mod error;
pub(super) mod queries;
pub(super) mod raw_queries;
pub mod sqlite_db;

use rusqlite::Row;
pub trait FromRow: Sized {
    fn from_row(row: &Row<'_>) -> rusqlite::Result<Self>;
}

pub trait FromColumn: Sized {
    fn from_column(row: &Row<'_>, column: &str) -> rusqlite::Result<Self>;
}
pub mod details;
pub mod journal;
pub mod sidebar;
pub mod task_actions;
pub mod task_repeat;
