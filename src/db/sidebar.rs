use super::{raw_queries::*, sqlite_db::Db};
use rusqlite::{Result, Transaction, named_params, params};
#[derive(Debug, PartialEq)]
pub struct SidebarItem {
    pub id: i64,
    pub folder: Option<i64>,
    pub project: Option<i64>,
    pub position: i64,
}
#[derive(serde::Serialize)]
pub struct WorkspaceItem {
    pub id: i64,
    pub parent: Option<i64>,
    pub folder: Option<i64>,
    pub project: Option<i64>,
    pub position: i64,
    pub name: String,
    pub notes: Option<String>,
    pub path: String,
    pub due: Option<String>,
    pub deferred: Option<String>,
    #[serde(skip)]
    pub repeat_schedule_id: Option<i64>,
    pub approach: Option<String>,
    pub complete_with_last: Option<bool>,
}

#[derive(serde::Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum SidebarDestination {
    Inside { folder: Option<i64> },
    Relative { anchor: i64, after: bool },
}

impl Db {
    pub fn workspace_projects(&self) -> Result<Vec<(i64, String)>> {
        Ok(self
            .workspace_sidebar()?
            .into_iter()
            .filter_map(|row| row.project.map(|id| (id, row.path)))
            .collect())
    }

    pub fn workspace_sidebar(&self) -> Result<Vec<WorkspaceItem>> {
        self.conn
            .prepare(WORKSPACE_PROJECTS)?
            .query_map([], |row| {
                Ok(WorkspaceItem {
                    id: row.get(0)?,
                    parent: row.get(1)?,
                    folder: row.get(2)?,
                    project: row.get(3)?,
                    position: row.get(4)?,
                    name: row.get(5)?,
                    notes: row.get("notes")?,
                    path: row.get(6)?,
                    due: row.get(9)?,
                    deferred: row.get(10)?,
                    repeat_schedule_id: row.get(11)?,
                    approach: row.get(7)?,
                    complete_with_last: row.get(8)?,
                })
            })?
            .collect()
    }

    pub fn sidebar(&self, parent: Option<i64>) -> Result<Vec<SidebarItem>> {
        self.conn.prepare("SELECT uniqueId,folderId,projectId,sortOrder FROM sidebar_items WHERE parentFolderId IS ? ORDER BY sortOrder")?.query_map([parent],|r|Ok(SidebarItem{id:r.get(0)?,folder:r.get(1)?,project:r.get(2)?,position:r.get(3)?}))?.collect()
    }
    pub fn create_folder(&mut self, name: &str, parent: Option<i64>, position: i64) -> Result<i64> {
        self.create_folder_at(name, parent, Some(position))
    }

    pub fn create_folder_at(
        &mut self,
        name: &str,
        parent: Option<i64>,
        position: Option<i64>,
    ) -> Result<i64> {
        let tx = super::journal::Write::begin(&mut self.conn)?;
        let folder = tx.query_row(CREATE_FOLDER, [name], |r| r.get(0))?;
        let position = sidebar_position(&tx, parent, position, None)?;
        insert_sidebar(&tx, parent, position, Some(folder), None)?;
        tx.commit()?;
        Ok(folder)
    }
    pub fn create_project(
        &mut self,
        name: &str,
        parent: Option<i64>,
        position: i64,
    ) -> Result<i64> {
        self.create_project_at(name, parent, Some(position))
    }

    pub fn create_project_at(
        &mut self,
        name: &str,
        parent: Option<i64>,
        position: Option<i64>,
    ) -> Result<i64> {
        let tx = super::journal::Write::begin(&mut self.conn)?;
        let project=tx.query_row(CREATE_PROJECT,named_params!{":name":name,":completion_approach":"Parallel",":context_id":None::<i64>,":deferred":None::<String>,":due":None::<String>},|r|r.get(0))?;
        let position = sidebar_position(&tx, parent, position, None)?;
        insert_sidebar(&tx, parent, position, None, Some(project))?;
        tx.commit()?;
        Ok(project)
    }
    pub fn move_sidebar(&mut self, id: i64, parent: Option<i64>, position: i64) -> Result<()> {
        let tx = super::journal::Write::begin(&mut self.conn)?;
        move_sidebar_in(&tx, id, parent, position)?;
        tx.commit()
    }

    pub fn move_sidebar_item(&mut self, id: i64, destination: SidebarDestination) -> Result<()> {
        let tx = super::journal::Write::begin(&mut self.conn)?;
        let (source, old) = sidebar_location(&tx, id)?;
        let (parent, position) = match destination {
            SidebarDestination::Inside { folder } => {
                (folder, sidebar_position(&tx, folder, None, Some(id))?)
            }
            SidebarDestination::Relative { anchor, after } => {
                if anchor == id {
                    return Ok(());
                }
                let (parent, position) = sidebar_location(&tx, anchor)?;
                let position_after_removal =
                    position - i64::from(source == parent && old < position);
                (parent, position_after_removal + i64::from(after))
            }
        };
        move_sidebar_in(&tx, id, parent, position)?;
        tx.commit()
    }
}

fn sidebar_location(tx: &Transaction<'_>, id: i64) -> Result<(Option<i64>, i64)> {
    tx.query_row(
        "SELECT parentFolderId, sortOrder FROM sidebar_items WHERE uniqueId=?",
        [id],
        |row| Ok((row.get(0)?, row.get(1)?)),
    )
}

fn sidebar_position(
    tx: &Transaction<'_>,
    parent: Option<i64>,
    position: Option<i64>,
    exclude: Option<i64>,
) -> Result<i64> {
    match position {
        Some(position) => Ok(position),
        None => tx.query_row(
            "SELECT count(*) FROM sidebar_items WHERE parentFolderId IS ? AND uniqueId IS NOT ?",
            params![parent, exclude],
            |row| row.get(0),
        ),
    }
}

fn move_sidebar_in(
    tx: &Transaction<'_>,
    id: i64,
    parent: Option<i64>,
    position: i64,
) -> Result<()> {
    let (source,old):(Option<i64>,i64)=tx.query_row(PLAN_SIDEBAR_MOVE,named_params!{":sidebar_item_id":id,":target_parent_folder_id":parent,":target_sort_order":position},|r|Ok((r.get(1)?,r.get(2)?)))?;
    if source == parent && old == position {
        return Ok(());
    }
    if source == parent {
        tx.execute(SHIFT_SIDEBAR_SIBLINGS_FOR_MOVE,named_params!{":sidebar_item_id":id,":source_parent_folder_id":source,":source_sort_order":old,":target_sort_order":position})?;
    } else {
        tx.execute(CLOSE_SIDEBAR_GAP, params![source, old])?;
        tx.execute(SHIFT_SIDEBAR_FOR_INSERT, params![parent, position])?;
    }
    tx.query_row(PLACE_SIDEBAR_ITEM,named_params!{":sidebar_item_id":id,":source_parent_folder_id":source,":source_sort_order":old,":target_parent_folder_id":parent,":target_sort_order":position},|_|Ok(()))?;
    Ok(())
}

pub(super) fn insert_sidebar(
    tx: &Transaction,
    parent: Option<i64>,
    position: i64,
    folder: Option<i64>,
    project: Option<i64>,
) -> Result<()> {
    tx.execute(SHIFT_SIDEBAR_FOR_INSERT, params![parent, position])?;
    tx.query_row(CREATE_SIDEBAR_ITEM,named_params!{":folder_id":folder,":project_id":project,":parent_folder_id":parent,":sort_order":position},|_|Ok(()))
}

#[derive(Clone, Copy)]
pub enum ProjectRemoval {
    MoveTasksToInbox,
    DeleteTasks,
}
impl Db {
    pub fn delete_project(&mut self, project: i64, action: ProjectRemoval) -> Result<()> {
        let tx = super::journal::Write::begin(&mut self.conn)?;
        let (parent, position): (Option<i64>, i64) = tx.query_row(
            "SELECT parentFolderId,sortOrder FROM sidebar_items WHERE projectId=? AND projectId<>1",
            [project],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )?;
        match action {
            ProjectRemoval::MoveTasksToInbox => {
                let offset: i64 = tx.query_row(
                    "SELECT count(*) FROM tasks WHERE projectId=1 AND parentId IS NULL",
                    [],
                    |r| r.get(0),
                )?;
                tx.execute("UPDATE tasks SET projectId=1,sortOrder=sortOrder+CASE WHEN parentId IS NULL THEN ? ELSE 0 END WHERE projectId=?",params![offset,project])?;
            }
            ProjectRemoval::DeleteTasks => {
                tx.execute(
                    "UPDATE tasks SET parentId=NULL WHERE projectId=?",
                    [project],
                )?;
                tx.execute("DELETE FROM tasks WHERE projectId=?", [project])?;
            }
        }
        tx.query_row(DELETE_EMPTY_PROJECT, [project], |_| Ok(()))?;
        tx.execute(CLOSE_SIDEBAR_GAP, params![parent, position])?;
        tx.commit()
    }
    pub fn delete_empty_folder(&mut self, folder: i64) -> Result<()> {
        let tx = super::journal::Write::begin(&mut self.conn)?;
        let (parent, position): (Option<i64>, i64) =
            tx.query_row(GET_FOLDER_SIDEBAR_ITEM, [folder], |r| {
                Ok((r.get(1)?, r.get(2)?))
            })?;
        tx.query_row(DELETE_EMPTY_FOLDER, [folder], |_| Ok(()))?;
        tx.execute(CLOSE_SIDEBAR_GAP, params![parent, position])?;
        tx.commit()
    }
}

impl Db {
    pub fn create_repeating_project(
        &mut self,
        name: &str,
        parent: Option<i64>,
        position: i64,
        due: Option<chrono::DateTime<chrono::Utc>>,
        deferred: Option<chrono::DateTime<chrono::Utc>>,
        schedule: &crate::types::repeat_schedule::RepeatSchedule,
    ) -> Result<i64> {
        let tx = super::journal::Write::begin(&mut self.conn)?;
        let id=tx.query_row(CREATE_PROJECT,named_params!{":name":name,":completion_approach":"Parallel",":context_id":None::<i64>,":deferred":deferred.map(|v|v.to_rfc3339()),":due":due.map(|v|v.to_rfc3339())},|r|r.get(0))?;
        insert_sidebar(&tx, parent, position, None, Some(id))?;
        let series = super::queries::query_create_repeat_schedule(&tx, schedule)?;
        tx.query_row(
            LINK_PROJECT_REPEAT_SCHEDULE,
            named_params! {":project_id":id,":schedule_id":series},
            |_| Ok(()),
        )?;
        tx.commit()?;
        Ok(id)
    }
}

impl Db {
    pub fn reorder_tag(&mut self, tag: i64, anchor: i64, after: bool) -> Result<()> {
        let tx = super::journal::Write::begin(&mut self.conn)?;
        tx.execute(
            REORDER_TAG,
            named_params! {":tag":tag,":anchor":anchor,":after":after},
        )?;
        tx.commit()
    }

    pub fn move_tag(&mut self, tag: i64, parent: Option<i64>) -> Result<()> {
        let tx = super::journal::Write::begin(&mut self.conn)?;
        tx.query_row(
            MOVE_TAG,
            named_params! {":tag":tag,":parent":parent},
            |_| Ok(()),
        )?;
        tx.commit()
    }

    pub fn project_reviews(&self, today: chrono::NaiveDate) -> Result<Vec<serde_json::Value>> {
        let today = today.to_string();
        self.conn
            .prepare(LIST_PROJECT_REVIEWS)?
            .query_map([&today], |row| {
                let next: String = row.get("nextReview")?;
                Ok(serde_json::json!({
                    "project":row.get::<_,i64>("uniqueId")?,
                    "name":row.get::<_,String>("name")?,
                    "days":row.get::<_,i64>("intervalDays")?,
                    "last":row.get::<_,Option<String>>("lastReviewed")?,
                    "next":next,"due":next<=today,
                }))
            })?
            .collect()
    }

    pub fn review_project(
        &mut self,
        project: i64,
        days: i64,
        mark: bool,
        today: chrono::NaiveDate,
    ) -> Result<()> {
        if !(1..=3650).contains(&days) {
            return Err(rusqlite::Error::InvalidQuery);
        }
        let tx = super::journal::Write::begin(&mut self.conn)?;
        tx.query_row(
            UPDATE_PROJECT_REVIEW,
            named_params! {
                ":project":project,":days":days,":mark":mark,":today":today.to_string()
            },
            |_| Ok(()),
        )?;
        tx.commit()
    }
}
