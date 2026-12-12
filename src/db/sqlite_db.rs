use super::queries::query_create_task;
use super::queries::query_shift_tasks;
use super::raw_queries::*;
use crate::DbInt;
use crate::db::FromRow;
use crate::db::app_config::{AppConfig, AppPreferences};
use crate::db::queries::query_create_repeat_schedule;
use crate::types::completable::task::CreateTaskRecord;
use rusqlite::Transaction;
use rusqlite::{Connection, TransactionBehavior, named_params};
use std::path::Path;
use tracing::{error, info, warn};

pub struct Db {
    pub(super) conn: Connection,
    pub(super) app_config: AppConfig,
}

impl Db {
    pub fn new(mut conn: Connection) -> rusqlite::Result<Self> {
        // SQLite's built-in lower() folds ASCII. Task names can contain any Unicode text.
        conn.create_scalar_function(
            "lower",
            1,
            rusqlite::functions::FunctionFlags::SQLITE_UTF8
                | rusqlite::functions::FunctionFlags::SQLITE_DETERMINISTIC
                | rusqlite::functions::FunctionFlags::SQLITE_INNOCUOUS,
            |ctx| {
                Ok(ctx
                    .get::<Option<String>>(0)?
                    .map(|text| text.to_lowercase()))
            },
        )?;
        conn.pragma_update(None, "foreign_keys", true)?;
        let tx = conn.transaction_with_behavior(TransactionBehavior::Immediate)?;
        let version: i64 = tx.query_row("PRAGMA user_version", [], |r| r.get(0))?;
        if version == 0 {
            let tables: i64 = tx.query_row(
                "SELECT count(*) FROM sqlite_schema WHERE name NOT LIKE 'sqlite_%'",
                [],
                |r| r.get(0),
            )?;
            if tables != 0 {
                return Err(rusqlite::Error::InvalidQuery);
            }
            tx.execute_batch(include_str!("../../db/migrations/001.sql"))?;
            tx.pragma_update(None, "user_version", 1)?;
        } else if !(1..=14).contains(&version) {
            return Err(rusqlite::Error::InvalidQuery);
        }
        if version < 2 {
            tx.execute_batch(include_str!("../../db/migrations/002.sql"))?;
            tx.pragma_update(None, "user_version", 2)?;
        }
        if version < 3 {
            tx.execute_batch(include_str!("../../db/migrations/003.sql"))?;
            tx.pragma_update(None, "user_version", 3)?;
        }
        if version < 4 {
            tx.execute_batch(include_str!("../../db/migrations/004.sql"))?;
            tx.pragma_update(None, "user_version", 4)?;
        }
        if version < 5 {
            tx.execute_batch(include_str!("../../db/migrations/005.sql"))?;
            tx.pragma_update(None, "user_version", 5)?;
        }
        if version < 6 {
            tx.execute_batch(include_str!("../../db/migrations/006.sql"))?;
            tx.pragma_update(None, "user_version", 6)?;
        }
        if version < 7 {
            tx.execute_batch(include_str!("../../db/migrations/007.sql"))?;
            tx.pragma_update(None, "user_version", 7)?;
        }
        if version < 8 {
            tx.execute_batch(include_str!("../../db/migrations/008.sql"))?;
            tx.pragma_update(None, "user_version", 8)?;
        }
        if version < 9 {
            tx.execute_batch(include_str!("../../db/migrations/009.sql"))?;
            tx.pragma_update(None, "user_version", 9)?;
        }
        if version < 10 {
            tx.execute_batch(include_str!("../../db/migrations/010.sql"))?;
            tx.pragma_update(None, "user_version", 10)?;
        }
        if version < 11 {
            tx.execute_batch(include_str!("../../db/migrations/011.sql"))?;
            tx.pragma_update(None, "user_version", 11)?;
        }
        if version < 12 {
            tx.execute_batch(include_str!("../../db/migrations/012.sql"))?;
            tx.pragma_update(None, "user_version", 12)?;
        }
        if version < 13 {
            tx.execute_batch(include_str!("../../db/migrations/013.sql"))?;
            tx.pragma_update(None, "user_version", 13)?;
        }
        if version < 14 {
            tx.execute_batch(include_str!("../../db/migrations/014.sql"))?;
            tx.pragma_update(None, "user_version", 14)?;
        }
        tx.commit()?;
        let app_config = conn.query_row(GET_APP_CONFIG, [], |row| AppConfig::from_row(row))?;
        Ok(Self { conn, app_config })
    }

    pub fn config(&self) -> &AppConfig {
        &self.app_config
    }

    pub fn set_preferences(&mut self, preferences: AppPreferences) -> rusqlite::Result<()> {
        self.conn.execute(
            UPDATE_APP_PREFERENCES,
            named_params! {
                ":locale": preferences.locale,
                ":due_minutes": preferences.due_minutes,
                ":deferred_minutes": preferences.deferred_minutes,
                ":text_size": preferences.text_size,
                ":enter_creates_next": preferences.enter_creates_next,
            },
        )?;
        self.app_config.preferences = preferences;
        Ok(())
    }

    pub fn appearance(&self) -> rusqlite::Result<String> {
        self.conn.query_row(
            "SELECT appearance FROM app_config WHERE uniqueId=1",
            [],
            |row| row.get(0),
        )
    }
    pub fn set_appearance(&self, value: &str) -> rusqlite::Result<()> {
        self.conn.execute(
            "UPDATE app_config SET appearance=? WHERE uniqueId=1",
            [value],
        )?;
        Ok(())
    }

    pub fn set_timezone(&mut self, zone: chrono_tz::Tz) -> rusqlite::Result<()> {
        self.conn.execute(
            "UPDATE app_config SET timeZone=? WHERE uniqueId=1",
            [zone.name()],
        )?;
        self.app_config.time_zone = zone;
        Ok(())
    }
    pub fn get_task(
        &self,
        id: i64,
    ) -> rusqlite::Result<crate::types::completable::task::FullTaskRecord> {
        self.conn.query_row(
            GET_TASK,
            [id],
            crate::types::completable::task::FullTaskRecord::from_row,
        )
    }

    pub fn capture(
        &mut self,
        name: &str,
        due: Option<chrono::DateTime<chrono::Utc>>,
    ) -> rusqlite::Result<i64> {
        self.capture_in_project(1, name, due)
    }

    pub fn capture_in_project(
        &mut self,
        project: i64,
        name: &str,
        due: Option<chrono::DateTime<chrono::Utc>>,
    ) -> rusqlite::Result<i64> {
        self.capture_under(project, None, name, due)
    }

    pub fn capture_under(
        &mut self,
        project: i64,
        parent: Option<i64>,
        name: &str,
        due: Option<chrono::DateTime<chrono::Utc>>,
    ) -> rusqlite::Result<i64> {
        let default = self.app_config.default_complete_with_last;
        let tx = self.get_transaction(TransactionBehavior::Immediate)?;
        let id = Self::capture_tx(&tx, project, parent, name, due, default)?;
        tx.commit()?;
        Ok(id)
    }

    pub(super) fn capture_tx(
        tx: &Transaction,
        project: i64,
        parent: Option<i64>,
        name: &str,
        due: Option<chrono::DateTime<chrono::Utc>>,
        complete_with_last: bool,
    ) -> rusqlite::Result<i64> {
        use crate::types::completable::shared::{CompletionApproach, Status};
        if let Some(id) = parent {
            if name.trim().is_empty() {
                return Err(rusqlite::Error::InvalidQuery);
            }
            tx.query_row(
                "SELECT 1 FROM tasks WHERE uniqueId=? AND projectId=? AND status='Active'",
                rusqlite::params![id, project],
                |_| Ok(()),
            )?;
        }
        let sort_order = tx.query_row(
            "SELECT count(*) FROM tasks WHERE projectId=? AND parentId IS ?",
            rusqlite::params![project, parent],
            |r| r.get(0),
        )?;
        let id = query_create_task(
            &tx,
            &CreateTaskRecord {
                name: name.into(),
                parent_id: parent,
                project_id: project,
                sort_order,
                context_id: None,
                due,
                deferred: None,
                flagged: false,
                repeat_schedule: None,
                status: Status::Active,
                completion_approach: CompletionApproach::Parallel,
                complete_with_last,
            },
        )?;

        Ok(id)
    }

    /// Create a new Transaction to enable succesive statements in a query
    #[tracing::instrument(level = "info", skip(self, _transaction_behavior))]
    fn get_transaction(
        &mut self,
        _transaction_behavior: TransactionBehavior,
    ) -> rusqlite::Result<super::journal::Write<'_>> {
        super::journal::Write::begin(&mut self.conn)
    }

    /// Instantiate a Sqlite connection
    #[tracing::instrument(level = "info", skip(path), fields(path = ?path.as_ref()))]
    pub fn connect(path: impl AsRef<Path>) -> rusqlite::Result<Self> {
        let connection = Connection::open(path)?;
        connection.pragma_update(None, "foreign_keys", "ON")?;
        Ok(Db::new(connection)?)
    }

    /// Create a new context in the database with the given name and optional parent id. Returns the
    /// unique id of the newly created context.
    #[tracing::instrument(level = "info", skip(self), fields(name, ?parent_id))]
    pub fn create_context(&mut self, name: &str, parent_id: Option<i64>) -> rusqlite::Result<i64> {
        let tx = super::journal::Write::begin(&mut self.conn)?;
        let id = tx.query_row(
            CREATE_CONTEXT,
            named_params! {":name":name,":parent_id":parent_id},
            |r| r.get(0),
        )?;
        tx.commit()?;
        Ok(id)
    }

    /// Create a new task in the database with the given parameters. Returns the unique id of the
    /// newly created task [and the id of new repeat schedule] record
    #[tracing::instrument(level = "info", skip(self), fields(?task_create_record))]
    pub fn create_task(
        &mut self,
        task_create_record: &CreateTaskRecord,
    ) -> rusqlite::Result<(DbInt, Option<DbInt>)> {
        let repeat_schedule = task_create_record.repeat_schedule.clone();
        let CreateTaskRecord {
            project_id,
            parent_id,
            sort_order,
            ..
        } = task_create_record;

        // Initiate transaction
        let tx = self.get_transaction(TransactionBehavior::Immediate)?;

        // Handle sort order shifting
        let _row_count = query_shift_tasks(&tx, *project_id, *parent_id, *sort_order)?;

        // Create the task in the db
        let task_id = query_create_task(&tx, &task_create_record)?;

        // [Optional] Create the repeat schedule
        let schedule_id_op = repeat_schedule
            .as_deref()
            .map(|schedule| query_create_repeat_schedule(&tx, schedule))
            .transpose()?;

        if let Some(schedule_id) = schedule_id_op {
            tx.query_row(
                LINK_TASK_REPEAT_SCHEDULE,
                named_params! {":schedule_id":schedule_id,":task_id":task_id},
                |_| Ok(()),
            )?;
        }
        tx.commit()?;

        Ok((task_id, schedule_id_op))
    }

    /// Permanently delete a folder and everything under it as one operation.
    /// Call this only after the user confirms the destructive action.
    #[tracing::instrument(level = "info", skip(self))]
    pub fn delete_folder_tree(&mut self, folder_id: i64) -> rusqlite::Result<()> {
        let tx = self.get_transaction(TransactionBehavior::Immediate)?;
        let (parent_folder_id, sort_order): (Option<i64>, i64) = tx.query_row(
            GET_FOLDER_SIDEBAR_ITEM,
            named_params! {":folder_id": folder_id},
            |row| Ok((row.get("parentFolderId")?, row.get("sortOrder")?)),
        )?;

        tx.execute(
            DETACH_FOLDER_TREE_TASKS,
            named_params! {":folder_id": folder_id},
        )?;
        tx.execute(
            DELETE_FOLDER_TREE_TASKS,
            named_params! {":folder_id": folder_id},
        )?;
        tx.execute(
            DELETE_FOLDER_TREE_PROJECTS,
            named_params! {":folder_id": folder_id},
        )?;

        loop {
            let deleted_ids = {
                let mut statement = tx.prepare(DELETE_FOLDER_TREE_LEAF_FOLDERS)?;
                let rows = statement.query_map(named_params! {":folder_id": folder_id}, |row| {
                    row.get::<_, i64>("uniqueId")
                })?;
                rows.collect::<rusqlite::Result<Vec<_>>>()?
            };
            if deleted_ids.contains(&folder_id) {
                break;
            }
            if deleted_ids.is_empty() {
                error!(
                    "No folders were deleted for folder_id {folder_id}. This may indicate a \
                    problem with the database integrity."
                );
                return Err(rusqlite::Error::QueryReturnedNoRows);
            }
        }

        tx.execute(
            CLOSE_SIDEBAR_GAP,
            named_params! {
                ":parent_folder_id": parent_folder_id,
                ":removed_sort_order": sort_order,
            },
        )?;
        tx.commit()
    }

    /// Move a task to a new parent and sort order. This is a complex operation that requires
    /// multiple queries to ensure that the task is moved correctly and that the sort orders of
    /// sibling tasks are updated accordingly. This function should be called within a transaction
    /// to ensure atomicity.
    #[tracing::instrument(
        level = "info",
        skip(self),
        fields(task_id, target_project_id, ?target_parent_id, target_sort_order)
    )]
    pub fn move_task(
        &mut self,
        task_id: DbInt,
        target_project_id: DbInt,
        target_parent_id: Option<DbInt>,
        target_sort_order: DbInt,
    ) -> rusqlite::Result<bool> {
        self.move_task_to_position(
            task_id,
            target_project_id,
            target_parent_id,
            Some(target_sort_order),
        )
    }

    pub fn move_task_to_position(
        &mut self,
        task_id: i64,
        target_project_id: i64,
        target_parent_id: Option<i64>,
        position: Option<i64>,
    ) -> rusqlite::Result<bool> {
        let tx = super::journal::Write::begin(&mut self.conn)?;
        let moved =
            Self::move_task_in(&tx, task_id, target_project_id, target_parent_id, position)?;
        tx.commit()?;
        Ok(moved)
    }

    pub fn outdent_task(&mut self, task_id: i64) -> rusqlite::Result<bool> {
        let tx = super::journal::Write::begin(&mut self.conn)?;
        let (project, parent, position): (i64, Option<i64>, i64) = tx.query_row(
            "SELECT p.projectId, p.parentId, p.sortOrder + 1
             FROM tasks t JOIN tasks p ON p.uniqueId=t.parentId
             WHERE t.uniqueId=? AND t.status='Active'",
            [task_id],
            |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?)),
        )?;
        let moved = Self::move_task_in(&tx, task_id, project, parent, Some(position))?;
        tx.commit()?;
        Ok(moved)
    }

    fn move_task_in(
        tx: &Transaction<'_>,
        task_id: i64,
        target_project_id: i64,
        target_parent_id: Option<i64>,
        position: Option<i64>,
    ) -> rusqlite::Result<bool> {
        const MOVED_ROW: usize = 4;
        let target_sort_order = match position {
            Some(value) => value,
            None => tx.query_row(
                "SELECT count(*) FROM tasks WHERE projectId=? AND parentId IS ? AND uniqueId<>?",
                rusqlite::params![target_project_id, target_parent_id, task_id],
                |row| row.get(0),
            )?,
        };
        let mut statement = tx.prepare(MOVE_TASK)?;

        let mut rows = statement.query(named_params! {
            ":task_id": task_id,
            ":target_project_id": target_project_id,
            ":target_parent_id": target_parent_id,
            ":target_sort_order": target_sort_order,
        })?;

        let mut num_tasks_moved = 0;
        let mut found_moved = false;
        while let Some(row) = rows.next()? {
            found_moved = found_moved || row.get(MOVED_ROW)?;
            num_tasks_moved += 1;
        }
        if found_moved {
            info!(
                "move_task: moved {num_tasks_moved} tasks for task_id {task_id} to project \
                {target_project_id}, parent {target_parent_id:?}, sort order {target_sort_order}."
            );
        } else {
            warn!(
                "move_task: no tasks were moved for task_id {task_id}. This may indicate that the \
                task was already in the target location or that the task does not exist."
            );
        }

        Ok(found_moved)
    }
}

#[cfg(test)]
mod tests {
    use super::Db;

    fn seeded_db() -> Db {
        let db = Db::connect(":memory:").unwrap();
        db.conn.execute_batch(
            "INSERT INTO folders (uniqueId, name) VALUES
                 (10, 'Work'), (11, 'APP-287'), (12, 'Nested');
             INSERT INTO projects (uniqueId, name, completeWithLast) VALUES
                 (20, 'Inside', 0), (21, 'Direct', 0), (22, 'Outside', 0);
             INSERT INTO sidebar_items (uniqueId, parentFolderId, folderId, sortOrder) VALUES
                 (100, NULL, 10, 0), (101, 10, 11, 0), (102, 11, 12, 0);
             INSERT INTO sidebar_items (uniqueId, parentFolderId, projectId, sortOrder) VALUES
                 (103, 12, 20, 0), (104, 10, 21, 1), (105, NULL, 22, 1);
             INSERT INTO tasks (uniqueId, name, projectId, parentId, sortOrder, completeWithLast, due) VALUES
                 (30, 'Parent', 20, NULL, 0, 0, '2026-11-01T12:00:00Z'),
                 (31, 'Child', 20, 30, 0, 0, NULL),
                 (32, 'Outside task', 22, NULL, 0, 0, NULL);
             INSERT INTO repeat_schedules (rruleSet, scheduleMode, basedOnDate)
             VALUES ('DTSTART:20261101T120000Z\nRRULE:FREQ=WEEKLY', 'Regularly', 'Due'); UPDATE tasks SET repeatScheduleId=1 WHERE uniqueId=30;",
        )
        .unwrap();
        db
    }

    #[test]
    fn delete_folder_tree_removes_only_its_contents() {
        let mut db = seeded_db();
        db.delete_folder_tree(10).unwrap();

        assert_eq!(
            db.conn
                .query_row("SELECT COUNT(*) FROM folders", [], |r| r.get::<_, i64>(0))
                .unwrap(),
            0
        );
        assert_eq!(
            db.conn
                .query_row(
                    "SELECT COUNT(*) FROM projects WHERE uniqueId IN (20, 21)",
                    [],
                    |r| r.get::<_, i64>(0)
                )
                .unwrap(),
            0
        );
        assert_eq!(
            db.conn
                .query_row(
                    "SELECT COUNT(*) FROM tasks WHERE uniqueId IN (30, 31)",
                    [],
                    |r| r.get::<_, i64>(0)
                )
                .unwrap(),
            0
        );
        assert_eq!(
            db.conn
                .query_row("SELECT COUNT(*) FROM repeat_schedules", [], |r| r
                    .get::<_, i64>(0))
                .unwrap(),
            0
        );
        assert_eq!(
            db.conn
                .query_row(
                    "SELECT sortOrder FROM sidebar_items WHERE projectId = 22",
                    [],
                    |r| r.get::<_, i64>(0)
                )
                .unwrap(),
            0
        );
        assert_eq!(
            db.conn
                .query_row("SELECT COUNT(*) FROM tasks WHERE uniqueId = 32", [], |r| {
                    r.get::<_, i64>(0)
                })
                .unwrap(),
            1
        );
        assert_eq!(
            db.conn
                .query_row("PRAGMA foreign_key_check", [], |r| r.get::<_, i64>(0))
                .err(),
            Some(rusqlite::Error::QueryReturnedNoRows)
        );
    }

    #[test]
    fn failed_delete_rolls_back_task_changes() {
        let mut db = seeded_db();
        db.conn
            .execute_batch(
                "CREATE TRIGGER reject_project_delete
             BEFORE DELETE ON projects WHEN OLD.uniqueId = 21
             BEGIN SELECT RAISE(ABORT, 'keep project'); END;",
            )
            .unwrap();

        assert!(db.delete_folder_tree(10).is_err());
        assert_eq!(
            db.conn
                .query_row("SELECT parentId FROM tasks WHERE uniqueId = 31", [], |r| {
                    r.get::<_, i64>(0)
                })
                .unwrap(),
            30
        );
        assert_eq!(
            db.conn
                .query_row("SELECT COUNT(*) FROM tasks WHERE uniqueId = 30", [], |r| {
                    r.get::<_, i64>(0)
                })
                .unwrap(),
            1
        );
        assert_eq!(
            db.conn
                .query_row("SELECT COUNT(*) FROM folders", [], |r| r.get::<_, i64>(0))
                .unwrap(),
            3
        );
    }
}
