use crate::db::{
    sqlite_db::Db,
    task_actions::{CompletionSettings, TaskDateField},
};
use chrono::{DateTime, Utc};
use serde::Deserialize;
use serde_json::{Value, json};
use std::ffi::{CStr, CString, c_char};
#[derive(Deserialize)]
#[serde(tag = "operation", rename_all = "snake_case")]
enum Request {
    UpcomingReminders {
        due: bool,
        minutes: u16,
        deferred: bool,
    },
    Appearance,
    Preferences,
    SetPreferences {
        preferences: crate::db::app_config::AppPreferences,
    },
    SetAppearance {
        value: String,
    },
    NormalizeDate {
        input: String,
        field: TaskDateField,
        zone: Option<String>,
    },
    QuickEntry {
        #[serde(default)]
        new_tags: Vec<String>,
        name: String,
        notes: Option<String>,
        project: i64,
        tags: Vec<i64>,
        zone: Option<String>,
        due: crate::db::task_actions::TaskDateEdit,
        deferred: crate::db::task_actions::TaskDateEdit,
    },
    Capture {
        name: String,
        due: Option<DateTime<Utc>>,
        project: Option<i64>,
        parent: Option<i64>,
    },
    Inbox,
    History {
        zone: Option<String>,
    },
    Search {
        query: String,
        zone: Option<String>,
    },
    SetTaskFlag {
        id: uuid::Uuid,
        flagged: bool,
    },
    Flagged {
        zone: Option<String>,
    },
    Forecast {
        zone: Option<String>,
        #[serde(default)]
        week: u32,
        #[serde(default)]
        agenda: bool,
        at: Option<DateTime<Utc>>,
    },
    Tags {
        zone: Option<String>,
    },
    ListTags,
    AddTaskTag {
        id: uuid::Uuid,
        name: String,
    },
    CreateTag {
        parent: Option<i64>,
        name: String,
    },
    ReorderTag {
        tag: i64,
        anchor: i64,
        after: bool,
    },
    MoveTag {
        tag: i64,
        parent: Option<i64>,
    },
    DeleteTag {
        tag: i64,
    },
    Reviews {
        zone: Option<String>,
    },
    ReviewProject {
        project: i64,
        days: i64,
        mark: bool,
        zone: Option<String>,
    },
    RenameTag {
        tag: i64,
        name: String,
    },
    Available {
        zone: Option<String>,
    },
    ProjectTasks {
        project: i64,
        zone: Option<String>,
    },
    Projects,
    Sidebar {
        zone: Option<String>,
    },
    RenameTask {
        id: uuid::Uuid,
        name: String,
        #[serde(flatten)]
        added_tags: crate::db::task_actions::TaskTagAdditions,
    },
    DeleteTask {
        id: uuid::Uuid,
    },
    DropTask {
        id: uuid::Uuid,
        at: DateTime<Utc>,
    },
    CompleteProject {
        project: i64,
        at: DateTime<Utc>,
    },
    EditProject {
        #[serde(default)]
        repeat: crate::db::task_repeat::RepeatEdit,
        project: i64,
        name: String,
        notes: Option<String>,
        settings: CompletionSettings,
        zone: String,
        due: crate::db::task_actions::TaskDateEdit,
        deferred: crate::db::task_actions::TaskDateEdit,
    },
    DeleteFolder { folder: i64 },
    DeleteProject { project: i64 },
    CreateFolder {
        name: String,
        parent: Option<i64>,
    },
    RenameFolder {
        folder: i64,
        name: String,
    },
    MoveSidebar {
        item: i64,
        destination: crate::db::sidebar::SidebarDestination,
    },
    CreateProject {
        name: String,
        parent: Option<i64>,
    },
    SetProjectCompletion {
        project: i64,
        settings: CompletionSettings,
    },
    OutdentTask {
        task: i64,
    },
    MoveTask {
        task: i64,
        project: i64,
        position: Option<i64>,
        parent: Option<i64>,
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
    CanUndo,
    Redo,
    CanRedo,
    EditTask {
        id: uuid::Uuid,
        name: String,
        notes: Option<String>,
        tags: Option<Vec<i64>>,
        completion: Option<CompletionSettings>,
        #[serde(flatten)]
        added_tags: crate::db::task_actions::TaskTagAdditions,
        #[serde(flatten)]
        edit: TaskScheduleEdit,
    },
    PreviewProject {
        project: i64,
        at: DateTime<Utc>,
        #[serde(flatten)]
        edit: TaskScheduleEdit,
    },
    PreviewRepeat {
        id: uuid::Uuid,
        at: DateTime<Utc>,
        #[serde(flatten)]
        edit: TaskScheduleEdit,
    },
    PendingActions,
    SyncCursor,
    SyncStatus,
    SetAutomaticSync { automatic: bool },
    RecordSyncSuccess,
    BindSyncServer { server_url: String },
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
        #[serde(default)]
        outline: bool,
    },
    GetTask {
        id: i64,
    },
}
#[derive(Deserialize)]
struct TaskScheduleEdit {
    #[serde(default)]
    due: crate::db::task_actions::TaskDateEdit,
    #[serde(default)]
    deferred: crate::db::task_actions::TaskDateEdit,
    #[serde(default)]
    repeat: crate::db::task_repeat::RepeatEdit,
    zone: Option<String>,
}

fn local_date(value: Option<DateTime<Utc>>, zone: chrono_tz::Tz) -> Option<String> {
    value.map(|date| {
        date.with_timezone(&zone)
            .format("%Y-%m-%d %H:%M")
            .to_string()
    })
}

fn active_tasks(
    db: &Db,
    project: Option<i64>,
    zone: chrono_tz::Tz,
    outline: bool,
    available: bool,
) -> rusqlite::Result<Value> {
    let rows = db.planning_outline(project, available, Utc::now())?;
    render_tasks(db, rows, zone, outline, project.is_some())
}

fn render_tasks(
    db: &Db,
    rows: Vec<crate::db::task_actions::OutlineTask>,
    zone: chrono_tz::Tz,
    outline: bool,
    include_ancestors: bool,
) -> rusqlite::Result<Value> {
    let rows = rows.into_iter()
        .filter(|row| outline || (row.task.parent_id.is_none()
                && matches!(row.task.status, crate::types::completable::shared::Status::Active)))
        .filter(|row| include_ancestors || matches!(row.task.status, crate::types::completable::shared::Status::Active))
        .map(|row| {
            let task = row.task;
            Ok(json!({
                "id": task.uuid, "key": task.unique_id, "name": task.name, "notes": task.notes,
                "project_name":row.project_name, "flagged":task.flagged, "due": task.due, "position": task.sort_order,
                "due_local": local_date(task.due, zone), "deferred_local": local_date(task.deferred, zone),
                "deferred_until": row.deferred_until,
                "timezone": zone.name(), "repeat": db.task_repeat(task.repeat_schedule)?,
                "tags": db.task_tags(task.unique_id)?, "project": task.project_id, "parent": task.parent_id, "active": matches!(task.status, crate::types::completable::shared::Status::Active),
                "reason": row.reason, "blocker": row.blocker, "has_active_children": row.has_active_children,
                "approach": task.completion_approach.to_string(), "complete_with_last": task.complete_with_last
            }))
        })
        .collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(Value::Array(rows))
}

fn dispatch(path: &str, request: &str) -> Result<Value, Box<dyn std::error::Error>> {
    let request = serde_json::from_str(request)?;
    let mut db = Db::connect(path)?;
    Ok(match request {
        Request::UpcomingReminders { due, minutes, deferred } => {
            json!(db.upcoming_reminders(due, minutes, deferred, Utc::now().timestamp())?)
        }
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
        Request::CanRedo => json!(db.can_redo()?),
        Request::Redo => json!({"redone":db.redo().map_err(|e| match e {
            rusqlite::Error::InvalidQuery => "Redo conflicts with a newer change.".to_owned(),
            other => other.to_string(),
        })?}),
        Request::CanUndo => json!(db.can_undo()?),
        Request::EditTask { id, name, notes, completion, tags, added_tags, edit } => {
            let zone = edit
                .zone
                .as_deref()
                .and_then(|zone| zone.parse().ok())
                .unwrap_or(db.config().time_zone);
            db.edit_tagged_task_with_notes(id, &name, [edit.due, edit.deferred], zone, edit.repeat, completion, tags, notes.as_deref(), &added_tags)?;
            json!({})
        }
        Request::PreviewProject {project,at,edit} => {
            let zone=edit.zone.as_deref().map(str::parse).transpose()?.unwrap_or(db.config().time_zone);
            let next=db.preview_project_repeat(project,[edit.due,edit.deferred],zone,edit.repeat,at)?;
            json!({"next":next.map(|[due,deferred]|json!({"due":local_date(due,zone),"deferred":local_date(deferred,zone)}))})
        },
        Request::PreviewRepeat { id, at, edit } => {
            let zone = edit
                .zone
                .as_deref()
                .and_then(|zone| zone.parse().ok())
                .unwrap_or(db.config().time_zone);
            let next =
                db.preview_task_repeat(id, [edit.due, edit.deferred], zone, edit.repeat, at)?;
            json!({ "next": next.map(|[due, deferred]| json!({
                "due": local_date(due, zone), "deferred": local_date(deferred, zone)
            })) })
        }
        Request::Undo => json!({"undone":db.undo()?}),
        Request::PendingActions => json!(db.pending_actions()?),
        Request::SyncCursor => json!(db.sync_cursor()?),
        Request::SyncStatus => json!(db.sync_status()?),
        Request::SetAutomaticSync { automatic } => {
            db.set_automatic_sync(automatic)?;
            json!({})
        }
        Request::RecordSyncSuccess => {
            db.record_sync_success()?;
            json!({})
        }
        Request::BindSyncServer { server_url } => {
            if !db.bind_sync_server(&server_url)? {
                return Err("This database is already using another sync server.".into());
            }
            json!({})
        }
        Request::AcceptEntry { entry } => {
            db.accept_entry(&entry)?;
            json!({})
        }
        Request::WatchInbox => json!(db.watch_inbox()?.into_iter()
            .map(|(id, name)| json!({"id":id,"name":name})).collect::<Vec<_>>()),
        Request::WatchEdit { id, edit } => {
            db.watch_edit(id, edit)?;
            json!({})
        }
        Request::Appearance => json!(db.appearance()?),
        Request::Preferences => json!(db.config().preferences),
        Request::SetPreferences { preferences } => {
            db.set_preferences(preferences)?;
            json!({})
        },
        Request::SetAppearance {value} => {db.set_appearance(&value)?;json!({})},
        Request::NormalizeDate { input, field, zone } => {
            let zone = zone
                .as_deref()
                .map(str::parse)
                .transpose()?
                .unwrap_or(db.config().time_zone);
            let local = field.parse_local(&input, zone, Utc::now(), &db.config().preferences)?;
            json!(local.format("%Y-%m-%d %H:%M").to_string())
        },
        Request::QuickEntry { name, notes, project, tags, new_tags, zone, due, deferred } => {
            let zone = zone.as_deref().map(str::parse).transpose()?.unwrap_or(db.config().time_zone);
            json!(db.quick_entry_with_details(
                &name, project, tags, new_tags, [due, deferred], zone, notes.as_deref()
            )?)
        },
        Request::Capture { name, due, project, parent } => {
            json!({"id":db.capture_under(project.unwrap_or(1), parent, &name,due)?})
        }
        Request::Projects => json!(
            db.workspace_projects()?
                .into_iter()
                .map(|(id, name)| { let project = db.get_project(id)?; Ok(json!({ "id":id,"name":name, "notes":project.notes, "approach":project.completion_approach.to_string(),"complete_with_last":project.complete_with_last })) })
                .collect::<rusqlite::Result<Vec<_>>>()?
        ),
        Request::RenameTask {id,name,added_tags} => {
            db.rename_task_with_tags(id, &name, &added_tags)?;
            json!({})
        },
        Request::DeleteTask {id} => { db.delete_task_tree(id)?;json!({}) },
        Request::DropTask {id,at} => json!({"successor":db.drop_outline_task(id,at)?}),
        Request::CompleteProject {project,at} => {db.complete_project(project,at)?;json!({})},
        Request::EditProject {project,name,notes,settings,zone,due,deferred,repeat} => {db.edit_project_with_notes(project,&name,[due,deferred],zone.parse()?,settings,repeat,notes.as_deref())?;json!({})},
        Request::Sidebar {zone} => {
            let zone=zone.as_deref().and_then(|s|s.parse().ok()).unwrap_or(db.config().time_zone);
            let mut rows=Vec::new();
            for item in db.workspace_sidebar()? {
                let mut row=serde_json::to_value(&item)?;
                row["due_local"]=json!(local_date(item.due.as_deref().map(str::parse).transpose()?,zone));
                row["deferred_local"]=json!(local_date(item.deferred.as_deref().map(str::parse).transpose()?,zone));
                row["repeat"]=json!(db.task_repeat(item.repeat_schedule_id)?);
                row["zone"]=json!(zone.name());
                rows.push(row);
            }
            json!(rows)
        },
        Request::DeleteFolder {folder} => {
            db.delete_folder_tree(folder)?;
            json!({})
        }
        Request::DeleteProject {project} => {
            db.delete_project(project, crate::db::sidebar::ProjectRemoval::DeleteTasks)?;
            json!({})
        }
        Request::CreateFolder { name, parent } => {
            let name = name.trim();
            if name.is_empty() { return Err("Enter a folder name.".into()); }
            json!(db.create_folder_at(name, parent, parent.is_none().then_some(0))?)
        }
        Request::RenameFolder { folder, name } => {
            let name = name.trim();
            if name.is_empty() { return Err("Enter a folder name.".into()); }
            db.rename_folder(folder, name)?;
            json!({})
        }
        Request::MoveSidebar { item, destination } => {
            db.move_sidebar_item(item, destination).map_err(|error| match error {
                rusqlite::Error::QueryReturnedNoRows => "This item cannot be moved to that destination.".into(),
                other => Box::<dyn std::error::Error>::from(other),
            })?;
            json!({})
        }
        Request::CreateProject { name, parent } => {
            json!(db.create_project_at(&name, parent, parent.is_none().then_some(0))?)
        }
        Request::SetProjectCompletion { project, settings } => {
            db.set_project_completion(project, settings)?;
            json!({})
        }
        Request::OutdentTask { task } => {
            if !db.outdent_task(task)? { return Err("Task could not be moved".into()); }
            json!({})
        }
        Request::MoveTask {
            task,
            project,
            position,
            parent,
        } => {
            if !db.move_task_to_position(task, project, parent, position)? {
                return Err("Task could not be moved".into());
            }
            json!({})
        }
        Request::History {zone} => {
            let zone = zone.as_deref().and_then(|s|s.parse().ok()).unwrap_or(db.config().time_zone);
            let rows = db.history_with_projects()?.into_iter().map(|(task,project)|Ok(json!({
                "id":task.uuid,"name":task.name,"project":project,"status":task.status.to_string(),
                "notes":task.notes,"tags":db.task_tags(task.unique_id)?,
                "modified_local":local_date(Some(task.modified),zone)
            }))).collect::<rusqlite::Result<Vec<_>>>()?;
            json!(rows)
        }
        Request::Search {query,zone} => {
            let rows = db.search_tasks(&query,Utc::now())?;
            render_tasks(&db,rows,zone.as_deref().and_then(|s|s.parse().ok()).unwrap_or(db.config().time_zone),true,false)?
        }
        Request::SetTaskFlag {id,flagged} => { db.set_task_flag(id,flagged)?; json!({}) }
        Request::Flagged {zone} => {
            let rows = db.flagged_tasks(Utc::now())?;
            render_tasks(&db,rows,zone.as_deref().and_then(|s|s.parse().ok()).unwrap_or(db.config().time_zone),true,false)?
        }
        Request::Inbox => active_tasks(&db, Some(1), db.config().time_zone, false,false)?,
        Request::Forecast {zone,week,agenda,at} => {
            let zone = zone.as_deref().and_then(|s| s.parse().ok()).unwrap_or(db.config().time_zone);
            let today = at.unwrap_or_else(Utc::now).with_timezone(&zone).date_naive();
            let week = if agenda { 0 } else { week };
            let start = today.checked_add_days(chrono::Days::new(u64::from(week)*7)).ok_or("Date out of range")?;
            let end = if agenda {
                None
            } else {
                Some(start.checked_add_days(chrono::Days::new(7)).ok_or("Date out of range")?)
            };
            let all = active_tasks(&db,None,zone,true,false)?;
            let mut rows = Vec::new();
            for task in all.as_array().ok_or("Invalid task list")? {
                let mut events = std::collections::BTreeMap::<chrono::NaiveDate,Vec<&str>>::new();
                for (field,label) in [("due_local","Due"),("deferred_local","Deferred")] {
                    if let Some(s) = task[field].as_str() {
                        let day = chrono::NaiveDateTime::parse_from_str(s,"%Y-%m-%d %H:%M")?.date();
                        if (day >= start && end.is_none_or(|end| day < end))
                            || (week == 0 && day < today && label == "Due") {
                            events.entry(day).or_default().push(label);
                        }
                    }
                }
                for (day,labels) in events {
                    let mut row = task.clone();
                    row["forecast_day"] = json!(day);
                    row["forecast_group"] = json!(if day<today {"Overdue".into()} else if day==today {"Today".into()} else {day.to_string()});
                    row["forecast_label"] = json!(labels.join(" · "));
                    rows.push(row);
                }
            }
            rows.sort_by(|a,b| a["forecast_day"].as_str().cmp(&b["forecast_day"].as_str()));
            json!(rows)
        }
        Request::ListTags => json!(db.contexts()?.into_iter().map(|t| json!({"id":t.id,"name":t.name,"parent":t.parent_id})).collect::<Vec<_>>()),
        Request::AddTaskTag {id, name} => {
            db.add_task_tag(id, &name)?;
            json!({})
        },
        Request::CreateTag {name,parent} => json!(db.create_context(name.trim(),parent)?),
        Request::ReorderTag {tag,anchor,after} => { db.reorder_tag(tag,anchor,after)?;json!({}) },
        Request::MoveTag {tag,parent} => {db.move_tag(tag,parent)?; json!({})},
        Request::DeleteTag {tag} => {db.delete_context(tag).map_err(|_|"Only empty, unused tags can be deleted.")?;json!({})},
        Request::Reviews {zone} => {
            let zone=zone.as_deref().map(str::parse).transpose()?.unwrap_or(db.config().time_zone);
            json!(db.project_reviews(Utc::now().with_timezone(&zone).date_naive())?)
        },
        Request::ReviewProject {project,days,mark,zone} => {
            let zone=zone.as_deref().map(str::parse).transpose()?.unwrap_or(db.config().time_zone);
            db.review_project(project,days,mark,Utc::now().with_timezone(&zone).date_naive())?;
            json!({})
        },
        Request::RenameTag {tag,name} => { db.rename_context(tag,name.trim())?; json!({}) },
        Request::Tags { zone } => active_tasks(&db,None,zone.as_deref().and_then(|s|s.parse().ok()).unwrap_or(db.config().time_zone),true,false)?,
        Request::Available { zone } => active_tasks(&db, None, zone.as_deref().and_then(|s| s.parse().ok()).unwrap_or(db.config().time_zone), true,true)?,
        Request::ProjectTasks { project, zone } => active_tasks(
            &db,
            Some(project),
            zone.as_deref()
                .and_then(|zone| zone.parse().ok())
                .unwrap_or(db.config().time_zone),
            true,false,
        )?,
        Request::Complete { id, at, outline } => {
            let successor = if outline { db.complete_outline_task(id, at)? } else { db.complete_uuid(id, at)? };
            json!({"successor":successor})
        }
        Request::GetTask { id } => {
            let t = db.get_task(id)?;
            json!({"id":id,"name":t.name,"notes":t.notes,"due":t.due.map(|dt|dt.to_rfc3339()),"status":t.status.to_string()})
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
