//! Portable before/after rows use UUIDs for foreign keys. Integer rowids stay local.
use rusqlite::{Connection, OptionalExtension, Result, Transaction, TransactionBehavior, params};
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};
use std::{collections::BTreeMap, ops::Deref};
use uuid::Uuid;

const TABLES: [&str; 8] = [
    "contexts",
    "folders",
    "repeat_schedules",
    "projects",
    "tasks",
    "sidebar_items",
    "task_tags",
    "project_reviews",
];
type Snapshot = BTreeMap<String, Value>;
#[derive(Serialize, Deserialize, Debug, Clone)]
pub struct Change {
    pub entity: Uuid,
    pub base_revision: i64,
    pub value: Option<Value>,
}
#[derive(Serialize, Deserialize, Debug, Clone)]
pub struct Action {
    pub id: Uuid,
    pub changes: Vec<Change>,
}
#[derive(Serialize, Deserialize, Debug, Clone)]
pub struct Entry {
    pub cursor: i64,
    pub action: Action,
}
#[derive(Serialize)]
pub struct SyncStatus {
    pub cursor: i64,
    pub server_url: Option<String>,
    pub pending: i64,
    pub conflicts: i64,
    pub automatic: bool,
    pub last_success: Option<i64>,
}
fn invalid<T>(_: T) -> rusqlite::Error {
    rusqlite::Error::InvalidQuery
}
fn reference(table: &str, col: &str) -> Option<&'static str> {
    match col {
        "contextId" => Some("contexts"),
        "taskId" => Some("tasks"),
        "projectId" => Some("projects"),
        "repeatScheduleId" => Some("repeat_schedules"),
        "folderId" | "parentFolderId" => Some("folders"),
        "parentId" if table == "contexts" => Some("contexts"),
        "parentId" if table == "tasks" => Some("tasks"),
        _ => None,
    }
}
fn snapshot(conn: &Connection) -> Result<Snapshot> {
    let mut data = Snapshot::new();
    for table in TABLES {
        let mut stmt = conn.prepare(&format!("SELECT * FROM {table}"))?;
        let columns: Vec<String> = stmt.column_names().iter().map(|s| s.to_string()).collect();
        let mut rows = stmt.query([])?;
        while let Some(row) = rows.next()? {
            let mut fields = Map::new();
            for (i, col) in columns.iter().enumerate() {
                if col == "uniqueId" || col == "uuid" {
                    continue;
                }
                let value = match row.get_ref(i)? {
                    rusqlite::types::ValueRef::Null => Value::Null,
                    rusqlite::types::ValueRef::Text(t) => {
                        Value::from(std::str::from_utf8(t).map_err(invalid)?)
                    }
                    rusqlite::types::ValueRef::Integer(n) => {
                        if let Some(target) = reference(table, col) {
                            Value::from(conn.query_row(
                                &format!("SELECT uuid FROM {target} WHERE uniqueId=?"),
                                [n],
                                |r| r.get::<_, String>(0),
                            )?)
                        } else {
                            Value::from(n)
                        }
                    }
                    _ => return Err(rusqlite::Error::InvalidQuery),
                };
                fields.insert(col.clone(), value);
            }
            data.insert(
                row.get("uuid")?,
                serde_json::json!({"table":table,"fields":fields}),
            );
        }
    }
    for (table, group) in [
        ("tasks", "projectId,parentId"),
        ("sidebar_items", "parentFolderId"),
    ] {
        let mut stmt = conn.prepare(&format!(
            "SELECT uuid,lag(uuid) OVER(PARTITION BY {group} ORDER BY sortOrder,uuid) FROM {table}"
        ))?;
        for row in stmt.query_map([], |r| {
            Ok((r.get::<_, String>(0)?, r.get::<_, Option<String>>(1)?))
        })? {
            let (id, after) = row?;
            data.get_mut(&id).unwrap()["afterSibling"] = serde_json::json!(after);
        }
    }
    Ok(data)
}
// Older snapshots omit tag order or notes.
fn matches_recorded_row(current: Option<&Value>, recorded: Option<&Value>) -> bool {
    if current == recorded {
        return true;
    }
    let (Some(current), Some(recorded)) = (current, recorded) else {
        return false;
    };
    let column = match recorded["table"].as_str() {
        Some("contexts") => "sortOrder",
        Some("tasks" | "projects") if current["fields"]["notes"].is_null() => "notes",
        _ => return false,
    };
    if recorded["fields"].get(column).is_some() {
        return false;
    }
    let mut comparable = current.clone();
    if let Some(fields) = comparable["fields"].as_object_mut() {
        fields.remove(column);
    }
    comparable == *recorded
}

enum JournalEdit {
    Normal,
    Undo(i64),
    Redo(i64),
}

pub(super) struct Write<'a> {
    tx: Transaction<'a>,
    before: Snapshot,
}
impl<'a> Deref for Write<'a> {
    type Target = Transaction<'a>;
    fn deref(&self) -> &Self::Target {
        &self.tx
    }
}
impl<'a> Write<'a> {
    pub fn begin(conn: &'a mut Connection) -> Result<Self> {
        let tx = conn.transaction_with_behavior(TransactionBehavior::Immediate)?;
        let before = snapshot(&tx)?;
        Ok(Self { tx, before })
    }
    pub fn commit(self) -> Result<()> {
        self.commit_as(JournalEdit::Normal)
    }
    fn commit_as(self, edit: JournalEdit) -> Result<()> {
        let after = snapshot(&self.tx)?;
        let ids = self
            .before
            .keys()
            .chain(after.keys())
            .collect::<std::collections::BTreeSet<_>>();
        let mut changes = Vec::new();
        let mut inverse = Vec::new();
        for id in ids {
            if self.before.get(id) == after.get(id) {
                continue;
            }
            let base_revision = revision(&self.tx, id)?;
            let entity = id.parse().map_err(invalid)?;
            changes.push(Change {
                entity,
                base_revision,
                value: after.get(id).cloned(),
            });
            inverse.push(Change {
                entity,
                base_revision: base_revision + 1,
                value: self.before.get(id).cloned(),
            });
            set_revision(&self.tx, id, base_revision + 1)?;
        }
        if !changes.is_empty() {
            let id = Uuid::new_v4();
            self.tx.execute(
                "INSERT INTO journal(id,body,inverse,undone) VALUES(?,?,?,?)",
                params![
                    id.to_string(),
                    serde_json::to_string(&Action { id, changes }).map_err(invalid)?,
                    serde_json::to_string(&inverse).map_err(invalid)?,
                    !matches!(edit, JournalEdit::Normal)
                ],
            )?;
            match edit {
                JournalEdit::Normal => self.tx.execute(
                    "UPDATE journal SET redoUndoSeq=NULL WHERE redoUndoSeq IS NOT NULL",
                    [],
                )?,
                JournalEdit::Undo(seq) => self.tx.execute(
                    "UPDATE journal SET undone=1, redoUndoSeq=? WHERE seq=?",
                    params![self.tx.last_insert_rowid(), seq],
                )?,
                JournalEdit::Redo(seq) => self.tx.execute(
                    "UPDATE journal SET undone=0, redoUndoSeq=NULL WHERE seq=?",
                    [seq],
                )?,
            };
        }
        self.tx.commit()
    }
}
fn revision(c: &Connection, id: &str) -> Result<i64> {
    Ok(c.query_row(
        "SELECT revision FROM entity_versions WHERE id=?",
        [id],
        |r| r.get(0),
    )
    .optional()?
    .unwrap_or(0))
}
fn set_revision(c: &Connection, id: &str, rev: i64) -> Result<()> {
    c.execute("INSERT INTO entity_versions VALUES(?,?) ON CONFLICT(id) DO UPDATE SET revision=excluded.revision",params![id,rev])?;
    Ok(())
}
impl super::sqlite_db::Db {
    pub fn pending_actions(&self) -> Result<Vec<Action>> {
        self.conn
            .prepare("SELECT body FROM journal WHERE sent=0 ORDER BY seq LIMIT 100")?
            .query_map([], |r| {
                serde_json::from_str(&r.get::<_, String>(0)?).map_err(invalid)
            })?
            .collect()
    }
    pub fn sync_cursor(&self) -> Result<i64> {
        self.conn
            .query_row("SELECT cursor FROM sync_state WHERE id=1", [], |r| r.get(0))
    }

    pub fn sync_status(&self) -> Result<SyncStatus> {
        self.conn.query_row(
            "SELECT cursor, serverUrl,
                (SELECT count(*) FROM journal WHERE sent=0),
                (SELECT count(*) FROM journal WHERE sent=-1),
                automatic, lastSuccess
             FROM sync_state WHERE id=1",
            [],
            |row| Ok(SyncStatus {
                cursor: row.get(0)?,
                server_url: row.get(1)?,
                pending: row.get(2)?,
                conflicts: row.get(3)?,
                automatic: row.get(4)?,
                last_success: row.get(5)?,
            }),
        )
    }

    pub fn bind_sync_server(&self, server_url: &str) -> Result<bool> {
        self.conn.execute(
            "UPDATE sync_state SET serverUrl=?1
             WHERE id=1 AND (serverUrl IS NULL OR serverUrl=?1)",
            [server_url],
        ).map(|rows| rows == 1)
    }

    pub fn set_automatic_sync(&self, automatic: bool) -> Result<()> {
        self.conn.execute(
            "UPDATE sync_state SET automatic=?1 WHERE id=1",
            [automatic],
        )?;
        Ok(())
    }

    pub fn record_sync_success(&self) -> Result<()> {
        self.conn.execute(
            "UPDATE sync_state SET lastSuccess=unixepoch() WHERE id=1",
            [],
        )?;
        Ok(())
    }
}

/// Apply full rows with foreign keys translated back to this device's rowids.
/// Trigger side effects are already included in the originating transaction.
fn restore(conn: &Connection, changes: &[Change]) -> Result<()> {
    use rusqlite::types::Value as Sql;
    let mut ids = BTreeMap::new();
    let mut next = BTreeMap::new();
    for table in TABLES {
        let mut stmt = conn.prepare(&format!("SELECT uuid,uniqueId FROM {table}"))?;
        let mut max = 0i64;
        for row in stmt.query_map([], |r| Ok((r.get::<_, String>(0)?, r.get::<_, i64>(1)?)))? {
            let (key, id) = row?;
            max = max.max(id);
            ids.insert(key, (table, id));
        }
        next.insert(table, max);
    }
    for change in changes {
        let key = change.entity.to_string();
        if revision(conn, &key)? != change.base_revision {
            return Err(rusqlite::Error::InvalidQuery);
        }
        if let Some(value) = &change.value {
            let table = TABLES
                .iter()
                .copied()
                .find(|t| Some(*t) == value["table"].as_str())
                .ok_or(rusqlite::Error::InvalidQuery)?;
            if let Some((existing, _)) = ids.get(&key) {
                if *existing != table {
                    return Err(rusqlite::Error::InvalidQuery);
                }
            } else {
                let id = next.get_mut(table).unwrap();
                *id += 1;
                ids.insert(key, (table, *id));
            }
        }
    }
    let triggers = rusqlite::config::DbConfig::SQLITE_DBCONFIG_ENABLE_TRIGGER;
    let fkeys = rusqlite::config::DbConfig::SQLITE_DBCONFIG_ENABLE_FKEY;
    conn.set_db_config(triggers, false)?;
    let result = (|| {
        conn.set_db_config(fkeys, false)?;
        for change in changes {
            let key = change.entity.to_string();
            let Some(&(table, id)) = ids.get(&key) else {
                continue;
            };
            let Some(value) = &change.value else {
                if table == "projects" && id == 1 {
                    return Err(rusqlite::Error::InvalidQuery);
                }
                conn.execute(&format!("DELETE FROM {table} WHERE uuid=?"), [key])?;
                continue;
            };
            let fields = value["fields"]
                .as_object()
                .ok_or(rusqlite::Error::InvalidQuery)?;
            let mut columns = vec!["uniqueId".to_owned(), "uuid".into()];
            let mut vals = vec![Sql::Integer(id), Sql::Text(key)];
            // Obtain identifiers from trusted schema metadata only.
            for col in conn.prepare("SELECT name FROM pragma_table_info(?) WHERE name NOT IN ('uniqueId','uuid') ORDER BY cid")?.query_map([table],|r|r.get::<_,String>(0))? {
                let col=col?;
                // Older changes leave fields introduced by later migrations alone.
                if matches!((table, col.as_str()), ("contexts", "sortOrder") | ("tasks" | "projects", "notes"))
                    && !fields.contains_key(&col)
                {
                    continue;
                }
                let val=fields.get(&col).ok_or(rusqlite::Error::InvalidQuery)?;
                vals.push(match val {
                    Value::Null=>Sql::Null,Value::String(s)=>if let Some(target)=reference(table,&col){
                        let (actual,n)=ids.get(s).ok_or(rusqlite::Error::InvalidQuery)?;
                        if *actual!=target{return Err(rusqlite::Error::InvalidQuery);}
                        Sql::Integer(*n)
                    }else{Sql::Text(s.clone())},Value::Number(n)=>Sql::Integer(n.as_i64().ok_or(rusqlite::Error::InvalidQuery)?),
                    _=>return Err(rusqlite::Error::InvalidQuery)
                });
                columns.push(format!("[{col}]"));
            }
            let binds = vec!["?"; columns.len()].join(",");
            let updates = columns[2..]
                .iter()
                .map(|col| format!("{col}=excluded.{col}"))
                .collect::<Vec<_>>()
                .join(",");
            conn.execute(&format!("INSERT INTO {table}({}) VALUES({binds}) ON CONFLICT(uuid) DO UPDATE SET {updates}",columns.join(",")),rusqlite::params_from_iter(vals))?;
        }
        // Use the recorded predecessor even if another device inserted into the list.
        for (table, group) in [
            ("tasks", "projectId,parentId"),
            ("sidebar_items", "parentFolderId"),
        ] {
            let mut groups: BTreeMap<String, Vec<String>> = BTreeMap::new();
            let mut owners = BTreeMap::new();
            let sql =
                format!("SELECT uuid,json_array({group}) FROM {table} ORDER BY sortOrder,uuid");
            for row in conn
                .prepare(&sql)?
                .query_map([], |r| Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?)))?
            {
                let (id, parent) = row?;
                owners.insert(id.clone(), parent.clone());
                groups.entry(parent).or_default().push(id);
            }
            let mut placements = changes
                .iter()
                .filter_map(|c| {
                    c.value.as_ref().filter(|v| v["table"] == table).map(|v| {
                        (
                            v["fields"]["sortOrder"].as_i64().unwrap_or(0),
                            c.entity.to_string(),
                            v["afterSibling"].as_str(),
                        )
                    })
                })
                .collect::<Vec<_>>();
            placements.sort_unstable();
            for (_, id, after) in placements {
                let list = groups.get_mut(&owners[&id]).unwrap();
                list.retain(|existing| existing != &id);
                let pos = match after {
                    Some(anchor) => {
                        list.iter()
                            .position(|x| x == anchor)
                            .ok_or(rusqlite::Error::InvalidQuery)?
                            + 1
                    }
                    None => 0,
                };
                list.insert(pos, id);
            }
            let mut update = conn.prepare(&format!(
                "UPDATE {table} SET sortOrder=?1 WHERE uuid=?2 AND sortOrder<>?1"
            ))?;
            for list in groups.values() {
                for (pos, id) in list.iter().enumerate() {
                    update.execute(params![pos as i64, id])?;
                }
            }
        }
        // Imports bypass triggers to avoid replaying effects twice. Recheck graph invariants.
        for query in [
            "SELECT 1 FROM tasks t JOIN tasks p ON p.uniqueId=t.parentId WHERE p.projectId<>t.projectId",
            "WITH RECURSIVE tree(id) AS (SELECT uniqueId FROM tasks WHERE parentId IS NULL UNION SELECT t.uniqueId FROM tasks t JOIN tree p ON t.parentId=p.id) SELECT 1 FROM tasks WHERE uniqueId NOT IN tree",
            "WITH RECURSIVE tree(id) AS (SELECT folderId FROM sidebar_items WHERE parentFolderId IS NULL UNION SELECT s.folderId FROM sidebar_items s JOIN tree p ON s.parentFolderId=p.id) SELECT 1 FROM folders WHERE uniqueId NOT IN (SELECT id FROM tree WHERE id IS NOT NULL)",
            "SELECT 1 FROM projects p WHERE uniqueId<>1 AND NOT EXISTS(SELECT 1 FROM sidebar_items s WHERE s.projectId=p.uniqueId)",
            "SELECT 1 FROM repeat_schedules s WHERE EXISTS(SELECT 1 FROM tasks WHERE repeatScheduleId=s.uniqueId) AND EXISTS(SELECT 1 FROM projects WHERE repeatScheduleId=s.uniqueId)",
            "SELECT 1 FROM (SELECT repeatScheduleId,due,[deferred] FROM tasks UNION ALL SELECT repeatScheduleId,due,[deferred] FROM projects) i JOIN repeat_schedules s ON i.repeatScheduleId=s.uniqueId WHERE (s.basedOnDate='Due' AND i.due IS NULL) OR (s.basedOnDate='Deferred' AND i.[deferred] IS NULL)",
        ] {
            if conn.prepare(query)?.exists([])? {
                return Err(rusqlite::Error::InvalidQuery);
            }
        }
        if conn.prepare("PRAGMA foreign_key_check")?.exists([])? {
            return Err(rusqlite::Error::InvalidQuery);
        }
        Ok(())
    })();
    let enabled_fk = conn.set_db_config(fkeys, true);
    conn.set_db_config(triggers, true)?;
    enabled_fk?;
    result
}
impl super::sqlite_db::Db {
    pub fn accept_entry(&mut self, entry: &Entry) -> Result<()> {
        let tx = self
            .conn
            .transaction_with_behavior(TransactionBehavior::Immediate)?;
        let cursor: i64 = tx.query_row("SELECT cursor FROM sync_state", [], |r| r.get(0))?;
        if cursor >= entry.cursor {
            return Ok(());
        }
        if cursor + 1 != entry.cursor {
            return Err(rusqlite::Error::InvalidQuery);
        }
        let id = entry.action.id.to_string();
        let own: Option<String> = tx
            .query_row("SELECT body FROM journal WHERE id=?", [&id], |r| r.get(0))
            .optional()?;
        if let Some(body) = own {
            if serde_json::from_str::<Value>(&body).map_err(invalid)?
                != serde_json::to_value(&entry.action).map_err(invalid)?
            {
                return Err(rusqlite::Error::InvalidQuery);
            }
            tx.execute("UPDATE journal SET sent=1 WHERE id=?", [id])?;
        } else {
            // Reconstruct confirmed state before applying remote commands. Preserve
            // conflicting pending commands for review, including their original payload.
            let pending = tx
                .prepare("SELECT seq,body,inverse FROM journal WHERE sent=0 ORDER BY seq")?
                .query_map([], |r| {
                    Ok((
                        r.get::<_, i64>(0)?,
                        r.get::<_, String>(1)?,
                        r.get::<_, String>(2)?,
                    ))
                })?
                .collect::<Result<Vec<_>>>()?;
            for (_, _, inverse) in pending.iter().rev() {
                let changes: Vec<Change> = serde_json::from_str(inverse).map_err(invalid)?;
                restore(&tx, &changes)?;
                for c in changes {
                    set_revision(&tx, &c.entity.to_string(), c.base_revision - 1)?;
                }
            }
            apply_changes(&tx, &entry.action.changes)?;
            for (seq, body, _) in pending {
                let action: Action = serde_json::from_str(&body).map_err(invalid)?;
                tx.execute_batch("SAVEPOINT replay")?;
                if apply_changes(&tx, &action.changes).is_err() {
                    tx.execute_batch("ROLLBACK TO replay; RELEASE replay")?;
                    tx.execute("UPDATE journal SET sent=-1 WHERE seq=?", [seq])?;
                } else {
                    tx.execute_batch("RELEASE replay")?;
                }
            }
        }
        tx.execute("UPDATE sync_state SET cursor=?", [entry.cursor])?;
        tx.commit()
    }
    pub fn can_undo(&self) -> Result<bool> {
        self.conn.query_row(
            "SELECT EXISTS(SELECT 1 FROM journal WHERE undone=0 AND sent>=0)",
            [],
            |row| row.get(0),
        )
    }

    pub fn can_redo(&self) -> Result<bool> {
        self.conn.query_row("SELECT EXISTS(SELECT 1 FROM journal j JOIN journal u ON u.seq=j.redoUndoSeq WHERE j.sent>=0 AND u.sent>=0)",[],|r|r.get(0))
    }

    pub fn redo(&mut self) -> Result<bool> {
        let tx = Write::begin(&mut self.conn)?;
        let record = tx.query_row("SELECT j.seq,j.body,j.inverse FROM journal j JOIN journal u ON u.seq=j.redoUndoSeq WHERE j.sent>=0 AND u.sent>=0 ORDER BY u.seq DESC LIMIT 1",[],|r|Ok((r.get::<_,i64>(0)?,r.get::<_,String>(1)?,r.get::<_,String>(2)?))).optional()?;
        let Some((seq, body, inverse)) = record else {
            return Ok(false);
        };
        let before: Vec<Change> = serde_json::from_str(&inverse).map_err(invalid)?;
        for change in before {
            if !matches_recorded_row(tx.before.get(&change.entity.to_string()), change.value.as_ref()) {
                return Err(rusqlite::Error::InvalidQuery);
            }
        }
        let mut action: Action = serde_json::from_str(&body).map_err(invalid)?;
        for change in &mut action.changes {
            change.base_revision = revision(&tx, &change.entity.to_string())?;
        }
        restore(&tx, &action.changes)?;
        tx.commit_as(JournalEdit::Redo(seq))?;
        Ok(true)
    }

    pub fn undo(&mut self) -> Result<bool> {
        let tx = Write::begin(&mut self.conn)?;
        let last: Option<(i64, String, String)> = tx
            .query_row(
                "SELECT seq,inverse,body FROM journal WHERE undone=0 AND sent>=0 ORDER BY seq DESC LIMIT 1",
                [],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
            )
            .optional()?;
        let Some((seq, undo, body)) = last else {
            return Ok(false);
        };
        let mut changes: Vec<Change> = serde_json::from_str(&undo).map_err(invalid)?;
        let action: Action = serde_json::from_str(&body).map_err(invalid)?;
        for change in &action.changes {
            if !matches_recorded_row(tx.before.get(&change.entity.to_string()), change.value.as_ref()) {
                return Err(rusqlite::Error::InvalidQuery);
            }
        }
        for change in &mut changes {
            change.base_revision = revision(&tx, &change.entity.to_string())?;
        }
        restore(&tx, &changes)?;
        tx.commit_as(JournalEdit::Undo(seq))?;
        Ok(true)
    }
}

fn apply_changes(tx: &Connection, changes: &[Change]) -> Result<()> {
    restore(tx, changes)?;
    for c in changes {
        set_revision(tx, &c.entity.to_string(), c.base_revision + 1)?;
    }
    Ok(())
}

impl super::sqlite_db::Db {
    pub fn conflicted_actions(&self) -> Result<Vec<Action>> {
        self.conn
            .prepare("SELECT body FROM journal WHERE sent=-1 ORDER BY seq")?
            .query_map([], |r| {
                serde_json::from_str(&r.get::<_, String>(0)?).map_err(invalid)
            })?
            .collect()
    }
}

/// Validate and materialize a server action inside the same transaction as its log entry.
pub fn apply_server_action(tx: &Transaction, action: &Action) -> Result<()> {
    apply_changes(tx, &action.changes)
}

impl super::sqlite_db::Db {
    pub fn resolve_conflict(&mut self, id: Uuid, apply_local: bool) -> Result<()> {
        let tx = Write::begin(&mut self.conn)?;
        let id = id.to_string();
        let body: String = tx.query_row(
            "SELECT body FROM journal WHERE id=? AND sent=-1",
            [&id],
            |r| r.get(0),
        )?;
        if apply_local {
            let mut action: Action = serde_json::from_str(&body).map_err(invalid)?;
            for c in &mut action.changes {
                c.base_revision = revision(&tx, &c.entity.to_string())?;
            }
            restore(&tx, &action.changes)?;
        }
        tx.execute("UPDATE journal SET sent=-2,undone=1 WHERE id=?", [id])?;
        tx.commit()
    }
}
