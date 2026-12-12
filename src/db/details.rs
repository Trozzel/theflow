use super::{journal::Write, raw_queries::*, sqlite_db::Db};
use chrono::{DateTime, Utc};
use rusqlite::{Result, Row, named_params};

#[derive(Debug)]
pub struct Context {
    pub id: i64,
    pub parent_id: Option<i64>,
    pub name: String,
    pub status: String,
}
#[derive(Debug)]
pub struct Project {
    pub id: i64,
    pub name: String,
    pub notes: Option<String>,
    pub status: String,
    pub context_id: Option<i64>,
    pub flagged: bool,
    pub due: Option<DateTime<Utc>>,
    pub deferred: Option<DateTime<Utc>>,
    pub completion_approach: crate::types::completable::shared::CompletionApproach,
    pub complete_with_last: bool,
    pub repeat_schedule_id: Option<i64>,
}
impl Project {
    fn read(r: &Row) -> Result<Self> {
        let date = |column: &str| {
            r.get::<_, Option<String>>(column)?
                .map(|v| {
                    DateTime::parse_from_rfc3339(&v)
                        .map(|d| d.to_utc())
                        .map_err(|_| rusqlite::Error::InvalidQuery)
                })
                .transpose()
        };
        Ok(Self {
            id: r.get("uniqueId")?,
            name: r.get("name")?,
            notes: r.get("notes")?,
            status: r.get("status")?,
            context_id: r.get("contextId")?,
            flagged: r.get("flagged")?,
            due: date("due")?,
            deferred: date("deferred")?,
            completion_approach: r
                .get::<_, String>("completionApproach")?
                .parse()
                .map_err(|_| rusqlite::Error::InvalidQuery)?,
            complete_with_last: r.get("completeWithLast")?,
            repeat_schedule_id: r.get("repeatScheduleId")?,
        })
    }
}
impl Db {
    pub fn contexts(&self) -> Result<Vec<Context>> {
        self.conn
            .prepare(LIST_CONTEXTS)?
            .query_map([], |r| {
                Ok(Context {
                    id: r.get("uniqueId")?,
                    parent_id: r.get("parentId")?,
                    name: r.get("name")?,
                    status: r.get("status")?,
                })
            })?
            .collect()
    }
    pub fn projects(&self) -> Result<Vec<Project>> {
        self.conn
            .prepare(LIST_PROJECTS)?
            .query_map([], Project::read)?
            .collect()
    }
    pub fn get_project(&self, id: i64) -> Result<Project> {
        self.conn.query_row(GET_PROJECT, [id], Project::read)
    }
    pub fn update_project_details(&mut self, project: &Project) -> Result<()> {
        let tx = Write::begin(&mut self.conn)?;
        tx.query_row(UPDATE_PROJECT_DETAILS,named_params!{":project_id":project.id,":name":project.name,":notes":project.notes,":context_id":project.context_id,
        ":flagged":project.flagged,":deferred":project.deferred.map(|d|d.to_rfc3339()),":due":project.due.map(|d|d.to_rfc3339()),
        ":completion_approach":project.completion_approach.to_string(),":complete_with_last":project.complete_with_last},|_|Ok(()))?;
        tx.commit()
    }
    pub fn set_project_completion(
        &mut self,
        id: i64,
        settings: super::task_actions::CompletionSettings,
    ) -> Result<()> {
        let tx = Write::begin(&mut self.conn)?;
        let (approach, complete_with_last): (String, bool) = tx.query_row(
            "SELECT completionApproach, completeWithLast FROM projects WHERE uniqueId=? AND uniqueId<>1 AND status='Active'",
            [id], |row| Ok((row.get(0)?, row.get(1)?)),
        )?;
        let new_approach = settings.approach.to_string();
        if approach != new_approach || complete_with_last != settings.complete_with_last {
            tx.execute(
                "UPDATE projects SET completionApproach=?, completeWithLast=? WHERE uniqueId=?",
                rusqlite::params![new_approach, settings.complete_with_last, id],
            )?;
        }
        tx.commit()
    }

    pub fn rename_folder(&mut self, id: i64, name: &str) -> Result<()> {
        let tx = Write::begin(&mut self.conn)?;
        tx.query_row(
            "UPDATE folders SET name=? WHERE uniqueId=? RETURNING uniqueId",
            rusqlite::params![name, id],
            |_| Ok(()),
        )?;
        tx.commit()
    }
    pub fn stop_repeating(&mut self, series: i64) -> Result<()> {
        let tx = Write::begin(&mut self.conn)?;
        tx.query_row(DELETE_REPEAT_SCHEDULE, [series], |_| Ok(()))?;
        tx.commit()
    }
}
