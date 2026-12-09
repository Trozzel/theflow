use super::{raw_queries::*, sqlite_db::Db};
use rusqlite::{Result, Transaction, named_params, params};
#[derive(Debug, PartialEq)]
pub struct SidebarItem {
    pub id: i64,
    pub folder: Option<i64>,
    pub project: Option<i64>,
    pub position: i64,
}
impl Db {
    pub fn workspace_projects(&self) -> Result<Vec<(i64, String)>> {
        self.conn
            .prepare(WORKSPACE_PROJECTS)?
            .query_map([], |row| Ok((row.get(0)?, row.get(1)?)))?
            .collect()
    }

    pub fn sidebar(&self, parent: Option<i64>) -> Result<Vec<SidebarItem>> {
        self.conn.prepare("SELECT uniqueId,folderId,projectId,sortOrder FROM sidebar_items WHERE parentFolderId IS ? ORDER BY sortOrder")?.query_map([parent],|r|Ok(SidebarItem{id:r.get(0)?,folder:r.get(1)?,project:r.get(2)?,position:r.get(3)?}))?.collect()
    }
    pub fn create_folder(&mut self, name: &str, parent: Option<i64>, position: i64) -> Result<i64> {
        let tx = super::journal::Write::begin(&mut self.conn)?;
        let folder = tx.query_row(CREATE_FOLDER, [name], |r| r.get(0))?;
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
        let tx = super::journal::Write::begin(&mut self.conn)?;
        let project=tx.query_row(CREATE_PROJECT,named_params!{":name":name,":completion_approach":"Parallel",":context_id":None::<i64>,":deferred":None::<String>,":due":None::<String>},|r|r.get(0))?;
        insert_sidebar(&tx, parent, position, None, Some(project))?;
        tx.commit()?;
        Ok(project)
    }
    pub fn move_sidebar(&mut self, id: i64, parent: Option<i64>, position: i64) -> Result<()> {
        let tx = super::journal::Write::begin(&mut self.conn)?;
        let (source,old):(Option<i64>,i64)=tx.query_row(PLAN_SIDEBAR_MOVE,named_params!{":sidebar_item_id":id,":target_parent_folder_id":parent,":target_sort_order":position},|r|Ok((r.get(1)?,r.get(2)?)))?;
        if source == parent {
            tx.execute(SHIFT_SIDEBAR_SIBLINGS_FOR_MOVE,named_params!{":sidebar_item_id":id,":source_parent_folder_id":source,":source_sort_order":old,":target_sort_order":position})?;
        } else {
            tx.execute(CLOSE_SIDEBAR_GAP, params![source, old])?;
            tx.execute(SHIFT_SIDEBAR_FOR_INSERT, params![parent, position])?;
        }
        tx.query_row(PLACE_SIDEBAR_ITEM,named_params!{":sidebar_item_id":id,":source_parent_folder_id":source,":source_sort_order":old,":target_parent_folder_id":parent,":target_sort_order":position},|_|Ok(()))?;
        tx.commit()
    }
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
