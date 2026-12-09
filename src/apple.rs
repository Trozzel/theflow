use crate::db::sqlite_db::Db;
use chrono::{DateTime, Utc};
use serde::Deserialize;
use serde_json::{Value, json};
use std::ffi::{CStr, CString, c_char};
#[derive(Deserialize)]
#[serde(tag = "operation", rename_all = "snake_case")]
enum Request {
    Capture {
        name: String,
        due: Option<DateTime<Utc>>,
        project: Option<i64>,
    },
    Inbox,
    ProjectTasks {
        project: i64,
    },
    Projects,
    CreateProject {
        name: String,
    },
    MoveTask {
        task: i64,
        project: i64,
        position: Option<i64>,
    },
    SetTimezone {
        zone: String,
    },
    GetTimezone,
    Conflicts,
    ResolveConflict {
        id: uuid::Uuid,
        apply_local: bool,
    },
    WatchInbox,
    Undo,
    PendingActions,
    SyncCursor,
    AcceptEntry {
        entry: crate::db::journal::Entry,
    },
    WatchEdit {
        id: uuid::Uuid,
        edit: crate::db::task_actions::WatchEdit,
    },
    Complete {
        id: uuid::Uuid,
        at: DateTime<Utc>,
    },
    GetTask {
        id: i64,
    },
}
fn active_tasks(db: &Db, project: i64) -> rusqlite::Result<Value> {
    let rows = db
        .list_tasks(project, None)?
        .into_iter()
        .filter(|task| {
            matches!(
                task.status,
                crate::types::completable::shared::Status::Active
            )
        })
        .map(|task| {
            json!({
                "id": task.uuid, "key": task.unique_id, "name": task.name,
                "due": task.due, "position": task.sort_order
            })
        })
        .collect::<Vec<_>>();
    Ok(Value::Array(rows))
}

fn dispatch(path: &str, request: &str) -> Result<Value, Box<dyn std::error::Error>> {
    let request = serde_json::from_str(request)?;
    let mut db = Db::connect(path)?;
    Ok(match request {
        Request::GetTimezone => json!(db.config().time_zone.name()),
        Request::SetTimezone { zone } => {
            db.set_timezone(zone.parse()?)?;
            json!({})
        }
        Request::ResolveConflict { id, apply_local } => {
            db.resolve_conflict(id, apply_local)?;
            json!({})
        }
        Request::Conflicts => json!(db.conflicted_actions()?),
        Request::Undo => json!({"undone":db.undo()?}),
        Request::PendingActions => json!(db.pending_actions()?),
        Request::SyncCursor => json!(db.sync_cursor()?),
        Request::AcceptEntry { entry } => {
            db.accept_entry(&entry)?;
            json!({})
        }
        Request::WatchInbox => json!(
            db.watch_inbox()?
                .into_iter()
                .map(|(id, name)| json!({"id":id,"name":name}))
                .collect::<Vec<_>>()
        ),
        Request::WatchEdit { id, edit } => {
            db.watch_edit(id, edit)?;
            json!({})
        }
        Request::Capture { name, due, project } => {
            json!({"id":db.capture_in_project(project.unwrap_or(1), &name,due)?})
        }
        Request::Projects => json!(
            db.workspace_projects()?
                .into_iter()
                .map(|(id, name)| json!({"id":id,"name":name}))
                .collect::<Vec<_>>()
        ),
        Request::CreateProject { name } => json!(db.create_project(&name, None, 0)?),
        Request::MoveTask {
            task,
            project,
            position,
        } => {
            if !db.move_task_to_position(task, project, None, position)? {
                return Err("Task could not be moved".into());
            }
            json!({})
        }
        Request::Inbox => active_tasks(&db, 1)?,
        Request::ProjectTasks { project } => active_tasks(&db, project)?,
        Request::Complete { id, at } => {
            json!({"successor":db.complete_uuid(id,at)?})
        }
        Request::GetTask { id } => {
            let t = db.get_task(id)?;
            json!({"id":id,"name":t.name,"due":t.due.map(|dt|dt.to_rfc3339()),"status":t.status.to_string()})
        }
    })
}
#[unsafe(no_mangle)]
unsafe extern "C" fn tf_request(path: *const c_char, request: *const c_char) -> *mut c_char {
    let reply = std::panic::catch_unwind(|| {
        if path.is_null() || request.is_null() {
            return json!({"error":"missing argument"});
        }
        let result = (|| {
            let path = unsafe { CStr::from_ptr(path) }.to_str()?;
            let request = unsafe { CStr::from_ptr(request) }.to_str()?;
            dispatch(path, request)
        })();
        match result {
            Ok(value) => json!({"result":value}),
            Err(e) => json!({"error":e.to_string()}),
        }
    })
    .unwrap_or_else(|_| json!({"error":"internal error"}));
    CString::new(reply.to_string()).unwrap().into_raw()
}
#[unsafe(no_mangle)]
unsafe extern "C" fn tf_free(value: *mut c_char) {
    if !value.is_null() {
        drop(unsafe { CString::from_raw(value) });
    }
}
