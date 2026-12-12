use std::{cell::Cell, rc::Rc};
use tf_scratch::{
    db::sqlite_db::Db,
    types::{
        completable::{
            shared::{CompletionApproach, Status},
            task::CreateTaskRecord,
        },
        repeat_schedule::{RepeatSchedule, RepeatScheduleBasedOnDate, RepeatScheduleMode},
    },
};
#[test]
fn drop_then_complete_repeating_task_across_dst() {
    let mut db = Db::connect(":memory:").unwrap();
    let context = db.create_context("Home", None).unwrap();
    let date = "2026-03-07T14:00:00Z".parse().unwrap();
    let schedule = RepeatSchedule {
        rrule_set: "DTSTART;TZID=America/New_York:20260307T090000\nRRULE:FREQ=DAILY"
            .parse()
            .unwrap(),
        remaining_completions: Some(Cell::new(1)),
        based_on_date: RepeatScheduleBasedOnDate::Due,
        schedule_mode: RepeatScheduleMode::Regularly,
    };
    let (task, series) = db
        .create_task(&CreateTaskRecord {
            name: "Walk".into(),
            project_id: 1,
            parent_id: None,
            sort_order: 0,
            status: Status::Active,
            context_id: Some(context),
            flagged: false,
            deferred: None,
            due: Some(date),
            repeat_schedule: Some(Rc::new(schedule)),
            completion_approach: CompletionApproach::Parallel,
            complete_with_last: false,
        })
        .unwrap();
    assert!(series.is_some());
    let mut details = db.get_task(task).unwrap();
    details.notes = Some("Use the park entrance.\nBring a bottle of water.".into());
    db.update_task_details(&details).unwrap();
    let uuid = details.uuid.parse().unwrap();
    use tf_scratch::db::task_actions::TaskDateEdit;
    let error = db
        .edit_task(uuid, "Walk", TaskDateEdit::Clear, TaskDateEdit::Keep)
        .unwrap_err();
    assert!(error.to_string().contains("requires the due date"));
    assert_eq!(db.get_task(task).unwrap().due, Some(date));
    let next = db
        .finish_task(task, Status::Dropped, date)
        .unwrap()
        .unwrap();
    let successor = db.get_task(next).unwrap();
    assert_eq!(
        successor.due.unwrap().to_rfc3339(),
        "2026-03-08T13:00:00+00:00"
    );
    assert_eq!(successor.repeat_schedule, series);
    assert_eq!(successor.notes, details.notes);
    assert!(db.undo().unwrap());
    assert!(db.redo().unwrap());
    let restored = db
        .list_tasks(1, None)
        .unwrap()
        .into_iter()
        .find(|t| t.uuid == successor.uuid)
        .unwrap();
    assert_eq!(restored.due, successor.due);
    assert_eq!(restored.notes, successor.notes);
    let next = restored.unique_id;
    assert!(
        db.finish_task(task, Status::Dropped, date)
            .unwrap()
            .is_none()
    );
    assert!(
        db.finish_task(next, Status::Completed, date)
            .unwrap()
            .is_none()
    );
    assert_eq!(db.task_history().unwrap().len(), 2);
}
#[test]
fn mixed_sidebar_move_preserves_order() {
    let mut db = Db::connect(":memory:").unwrap();
    let f = db.create_folder("Home", None, 0).unwrap();
    let p = db.create_project("Errands", None, 0).unwrap();
    let id = db.sidebar(None).unwrap()[0].id;
    db.move_sidebar(id, Some(f), 0).unwrap();
    assert_eq!(db.sidebar(None).unwrap()[0].position, 0);
    assert_eq!(db.sidebar(Some(f)).unwrap()[0].project, Some(p));
}

#[test]
fn project_completion_copies_tasks_after_actual_completion() {
    let mut db = Db::connect(":memory:").unwrap();
    let schedule = RepeatSchedule {
        rrule_set: "DTSTART:20260105T090000Z\nRRULE:FREQ=WEEKLY;BYDAY=MO"
            .parse()
            .unwrap(),
        remaining_completions: None,
        based_on_date: RepeatScheduleBasedOnDate::Due,
        schedule_mode: RepeatScheduleMode::FromCompletion,
    };
    let due = "2026-01-05T09:00:00Z".parse().unwrap();
    let p = db
        .create_repeating_project("Review", None, 0, Some(due), None, &schedule)
        .unwrap();
    let child = db.capture("Check receipts", Some(due)).unwrap();
    assert!(db.move_task(child, p, None, 0).unwrap());
    let mut project = db.get_project(p).unwrap();
    project.notes = Some("Use the monthly folder.".into());
    db.update_project_details(&project).unwrap();
    let mut task = db.get_task(child).unwrap();
    task.notes = Some("Include online purchases.".into());
    db.update_task_details(&task).unwrap();
    let next = db
        .finish_project(
            p,
            Status::Completed,
            "2026-01-21T09:00:00Z".parse().unwrap(),
        )
        .unwrap()
        .unwrap();
    let copied = db.list_tasks(next, None).unwrap();
    assert_eq!(copied.len(), 1);
    assert_ne!(copied[0].unique_id, child);
    assert_eq!(copied[0].notes, task.notes);
    assert_eq!(db.get_project(next).unwrap().notes, project.notes);
    assert_eq!(
        copied[0].due.unwrap().to_rfc3339(),
        "2026-01-26T09:00:00+00:00"
    );
}
#[test]
fn sync_replays_and_undo_retains_cursor() {
    use tf_scratch::db::journal::Entry;
    let mut a = Db::connect(":memory:").unwrap();
    let mut b = Db::connect(":memory:").unwrap();
    a.capture("Review", None).unwrap();
    let entry = Entry {
        cursor: 1,
        action: a.pending_actions().unwrap().remove(0),
    };
    a.accept_entry(&entry).unwrap();
    b.accept_entry(&entry).unwrap();
    b.accept_entry(&entry).unwrap();
    assert_eq!(b.list_tasks(1, None).unwrap().len(), 1);
    assert!(a.pending_actions().unwrap().is_empty());
    assert!(a.undo().unwrap());
    let undo = Entry {
        cursor: 2,
        action: a.pending_actions().unwrap().remove(0),
    };
    b.accept_entry(&undo).unwrap();
    assert!(b.list_tasks(1, None).unwrap().is_empty());
    assert!(!a.undo().unwrap());
}

#[test]
fn two_offline_captures_converge_and_duplicate_completion_is_retained_for_review() {
    use tf_scratch::db::journal::Entry;
    let mut a = Db::connect(":memory:").unwrap();
    let mut b = Db::connect(":memory:").unwrap();
    a.capture("One", None).unwrap();
    b.capture("Two", None).unwrap();
    let first = Entry {
        cursor: 1,
        action: a.pending_actions().unwrap().remove(0),
    };
    a.accept_entry(&first).unwrap();
    b.accept_entry(&first).unwrap();
    let second = Entry {
        cursor: 2,
        action: b.pending_actions().unwrap().remove(0),
    };
    b.accept_entry(&second).unwrap();
    a.accept_entry(&second).unwrap();
    assert_eq!(a.watch_inbox().unwrap(), b.watch_inbox().unwrap());
    let at = "2026-12-08T09:00:00Z".parse().unwrap();
    for db in [&mut a, &mut b] {
        let id = db
            .list_tasks(1, None)
            .unwrap()
            .into_iter()
            .find(|t| t.name == "One")
            .unwrap()
            .unique_id;
        db.finish_task(id, Status::Completed, at).unwrap();
    }
    let third = Entry {
        cursor: 3,
        action: a.pending_actions().unwrap().remove(0),
    };
    a.accept_entry(&third).unwrap();
    b.accept_entry(&third).unwrap();
    assert!(b.pending_actions().unwrap().is_empty());
    assert_eq!(b.conflicted_actions().unwrap().len(), 1);
    assert_eq!(a.watch_inbox().unwrap(), b.watch_inbox().unwrap());
}
#[test]
fn upgrade_keeps_tasks_and_watch_retries_apply_once() {
    let path = std::env::temp_dir().join(uuid::Uuid::new_v4().to_string());
    let c = rusqlite::Connection::open(&path).unwrap();
    c.execute_batch(include_str!("../db/migrations/001.sql"))
        .unwrap();
    c.execute_batch("PRAGMA user_version=1; INSERT INTO tasks(name,sortOrder,completeWithLast) VALUES('Before upgrade',0,0)").unwrap();
    drop(c);
    let mut db = Db::connect(&path).unwrap();
    assert_eq!(db.get_task(1).unwrap().name, "Before upgrade");
    let action = uuid::Uuid::new_v4();
    for _ in 0..2 {
        db.watch_edit(
            action,
            tf_scratch::db::task_actions::WatchEdit::Capture {
                name: "Watch task".into(),
            },
        )
        .unwrap();
    }
    assert_eq!(db.list_tasks(1, None).unwrap().len(), 2);
    drop(db);
    std::fs::remove_file(path).unwrap();
}

#[test]
fn nested_sequence_blocks_until_first_group_finishes() {
    let mut db = Db::connect(":memory:").unwrap();
    let p = db.create_project("Serial", None, 0).unwrap();
    let mut project = db.get_project(p).unwrap();
    project.completion_approach = CompletionApproach::Sequential;
    project.complete_with_last = true;
    db.update_project_details(&project).unwrap();
    let group = db.capture("Group", None).unwrap();
    db.move_task(group, p, None, 0).unwrap();
    let mut details = db.get_task(group).unwrap();
    details.completion_approach = CompletionApproach::Sequential;
    details.complete_with_last = true;
    db.update_task_details(&details).unwrap();
    let next = db.capture("Then", None).unwrap();
    db.move_task(next, p, None, 1).unwrap();
    let first = db.capture("First", None).unwrap();
    db.move_task(first, p, Some(group), 0).unwrap();
    let second = db.capture("Second", None).unwrap();
    db.move_task(second, p, Some(group), 1).unwrap();
    let now = chrono::Utc::now();
    for id in [first, second, next] {
        assert_eq!(
            db.available_tasks(now)
                .unwrap()
                .iter()
                .map(|r| r.unique_id)
                .collect::<Vec<_>>(),
            vec![id]
        );
        db.finish_task(id, Status::Completed, now).unwrap();
    }
    assert_eq!(db.get_project(p).unwrap().status, "Completed");
}
#[test]
fn failed_series_attachment_rolls_back_shift_and_schedule() {
    let mut db = Db::connect(":memory:").unwrap();
    let first = db.capture("Keep", None).unwrap();
    let bad = CreateTaskRecord {
        name: "Missing due".into(),
        project_id: 1,
        parent_id: None,
        context_id: db.get_task(first).unwrap().context_id,
        sort_order: 0,
        status: Status::Active,
        flagged: false,
        due: None,
        deferred: None,
        complete_with_last: false,
        completion_approach: CompletionApproach::Parallel,
        repeat_schedule: Some(Rc::new(RepeatSchedule {
            rrule_set: "DTSTART:20261208T090000Z\nRRULE:FREQ=DAILY"
                .parse()
                .unwrap(),
            schedule_mode: RepeatScheduleMode::Regularly,
            based_on_date: RepeatScheduleBasedOnDate::Due,
            remaining_completions: None,
        })),
    };
    assert!(db.create_task(&bad).is_err());
    assert_eq!(db.list_tasks(1, None).unwrap().len(), 1);
    assert_eq!(db.get_task(first).unwrap().sort_order, 0);
    assert_eq!(db.pending_actions().unwrap().len(), 1);
}

#[test]
fn simultaneous_offline_completions_create_one_successor_then_until_stops() {
    use tf_scratch::db::journal::Entry;
    let mut a = Db::connect(":memory:").unwrap();
    let mut b = Db::connect(":memory:").unwrap();
    let date = "2026-12-08T09:00:00Z".parse().unwrap();
    let context = a.create_context("Desk", None).unwrap();
    a.create_task(&CreateTaskRecord {
        name: "Daily".into(),
        project_id: 1,
        parent_id: None,
        context_id: Some(context),
        sort_order: 0,
        status: Status::Active,
        flagged: false,
        due: Some(date),
        deferred: None,
        complete_with_last: false,
        completion_approach: CompletionApproach::Parallel,
        repeat_schedule: Some(Rc::new(RepeatSchedule {
            rrule_set: "DTSTART:20261208T090000Z\nRRULE:FREQ=DAILY;UNTIL=20261209T090000Z"
                .parse()
                .unwrap(),
            schedule_mode: RepeatScheduleMode::Regularly,
            based_on_date: RepeatScheduleBasedOnDate::Due,
            remaining_completions: None,
        })),
    })
    .unwrap();
    let mut cursor = 0;
    for action in a.pending_actions().unwrap() {
        cursor += 1;
        let e = Entry { cursor, action };
        a.accept_entry(&e).unwrap();
        b.accept_entry(&e).unwrap();
    }
    let uuid = a.watch_inbox().unwrap()[0].0.parse().unwrap();
    for db in [&mut a, &mut b] {
        assert!(db.complete_uuid(uuid, date).unwrap().is_some());
    }
    for action in a.pending_actions().unwrap() {
        cursor += 1;
        let e = Entry { cursor, action };
        a.accept_entry(&e).unwrap();
        b.accept_entry(&e).unwrap();
        b.accept_entry(&e).unwrap();
    }
    let inbox = b.watch_inbox().unwrap();
    assert_eq!(inbox.len(), 1);
    assert_eq!(a.watch_inbox().unwrap(), inbox);
    assert_eq!(b.task_history().unwrap().len(), 1);
    assert!(
        b.complete_uuid(inbox[0].0.parse().unwrap(), date)
            .unwrap()
            .is_none()
    );
}

#[test]
fn task_edit_handles_clock_changes_and_preserves_unspecified_dates() {
    use tf_scratch::db::task_actions::TaskDateEdit::{Keep, Set};
    let mut db = Db::connect(":memory:").unwrap();
    assert!(!db.can_undo().unwrap());
    let original_due = "2026-12-10T14:03:53Z".parse().unwrap();
    let id = db.capture("Call", Some(original_due)).unwrap();
    let uuid = db.get_task(id).unwrap().uuid.parse().unwrap();
    db.set_timezone(chrono_tz::America::New_York).unwrap();

    for (local, expected) in [
        ("2026-03-08 02:30", "does not exist"),
        ("2026-11-01 01:30", "occurs twice"),
    ] {
        let error = db
            .edit_task(
                uuid,
                "Changed",
                Keep,
                Set {
                    local: local.into(),
                },
            )
            .unwrap_err();
        assert!(error.to_string().contains(expected));
        assert_eq!(db.get_task(id).unwrap().name, "Call");
    }

    db.edit_task(
        uuid,
        "Phone call",
        Keep,
        Set {
            local: "2026-12-10 08:00".into(),
        },
    )
    .unwrap();
    let edited = db.get_task(id).unwrap();
    assert_eq!(edited.due, Some(original_due));
    assert_eq!(
        edited.deferred.unwrap().to_rfc3339(),
        "2026-12-10T13:00:00+00:00"
    );
    db.edit_task(uuid, "Phone call", Keep, Keep).unwrap();
    assert!(db.undo().unwrap());
    let restored = db.get_task(id).unwrap();
    assert_eq!(restored.name, "Call");
    assert_eq!(restored.due, Some(original_due));
    assert!(restored.deferred.is_none());
    assert!(db.undo().unwrap());
    assert!(!db.undo().unwrap());
}

#[test]
fn repeat_preview_matches_completion_and_undo_restores_the_series() {
    use serde_json::json;
    use tf_scratch::db::{task_actions::TaskDateEdit as DateEdit, task_repeat::RepeatEdit};
    let mut db = Db::connect(":memory:").unwrap();
    let due = "2026-03-03T14:00:00Z".parse().unwrap();
    let id = db.capture("Weekly review", Some(due)).unwrap();
    let uuid = db.get_task(id).unwrap().uuid.parse().unwrap();
    let zone = chrono_tz::America::New_York;
    let preset = || {
        serde_json::from_value(json!({
            "kind":"set", "settings":{
                "frequency":"WEEKLY", "interval":1, "mode":"Regularly",
                "based_on":"Due", "weekdays":["TU", "WE"],
                "end":{"kind":"after","completions":2}
            }
        }))
        .unwrap()
    };

    db.edit_task_with_repeat(
        uuid,
        "Weekly review",
        [
            DateEdit::Keep,
            DateEdit::Set {
                local: "2026-03-03 08:00".into(),
            },
        ],
        zone,
        preset(),
    )
    .unwrap();
    let saved = db.get_task(id).unwrap();
    let series = saved.repeat_schedule.unwrap();
    let at = "2026-03-09T14:00:00Z".parse().unwrap();
    let keep = || [DateEdit::Keep, DateEdit::Keep];
    let pending = db.pending_actions().unwrap().len();
    let preview = db
        .preview_task_repeat(
            uuid,
            keep(),
            chrono_tz::Europe::Berlin,
            RepeatEdit::Keep,
            at,
        )
        .unwrap()
        .unwrap();
    assert_eq!(db.pending_actions().unwrap().len(), pending);
    assert_eq!(
        db.task_repeat(Some(series)).unwrap().unwrap()["zone"],
        "America/New_York"
    );
    assert_eq!(
        preview[0].unwrap().to_rfc3339(),
        "2026-03-04T14:00:00+00:00"
    );
    assert_eq!(
        preview[1].unwrap().to_rfc3339(),
        "2026-03-04T13:00:00+00:00"
    );

    let next_id = db.complete_uuid(uuid, at).unwrap().unwrap();
    let next = db.get_task(next_id).unwrap();
    assert_eq!([next.due, next.deferred], preview);
    let next_uuid = next.uuid.parse().unwrap();
    assert!(
        db.preview_task_repeat(next_uuid, keep(), zone, RepeatEdit::Keep, at)
            .unwrap()
            .is_none()
    );
    assert!(db.undo().unwrap());
    assert!(db.get_task(next_id).is_err());
    assert!(matches!(db.get_task(id).unwrap().status, Status::Active));
    assert_eq!(
        db.task_repeat(Some(series)).unwrap().unwrap()["settings"]["end"]["completions"],
        2
    );

    assert!(db.redo().unwrap());
    let replayed = db
        .list_tasks(1, None)
        .unwrap()
        .into_iter()
        .find(|task| task.uuid == next.uuid)
        .unwrap();
    assert_eq!([replayed.due, replayed.deferred], preview);
    assert!(
        db.preview_task_repeat(next_uuid, keep(), zone, RepeatEdit::Keep, at)
            .unwrap()
            .is_none()
    );
    assert!(db.undo().unwrap());
    let next_id = db.complete_uuid(uuid, at).unwrap().unwrap();
    let next_uuid = db.get_task(next_id).unwrap().uuid.parse().unwrap();
    let mut revised = db.task_repeat(Some(series)).unwrap().unwrap()["settings"].clone();
    revised["interval"] = 3.into();
    let edit = serde_json::from_value(json!({"kind":"set", "settings": revised})).unwrap();
    db.edit_task_with_repeat(
        next_uuid,
        "Weekly review",
        keep(),
        chrono_tz::Europe::Berlin,
        edit,
    )
    .unwrap();
    let replacement = db.get_task(next_id).unwrap().repeat_schedule.unwrap();
    assert_ne!(replacement, series);
    assert_eq!(db.get_task(id).unwrap().repeat_schedule, Some(series));
    assert_eq!(
        db.task_repeat(Some(replacement)).unwrap().unwrap()["zone"],
        "America/New_York"
    );
    db.edit_task_with_repeat(next_uuid, "Weekly review", keep(), zone, RepeatEdit::Remove)
        .unwrap();
    assert!(db.get_task(next_id).unwrap().repeat_schedule.is_none());
    assert!(db.undo().unwrap());
    assert_eq!(
        db.task_repeat(db.get_task(next_id).unwrap().repeat_schedule)
            .unwrap()
            .unwrap()["settings"]["interval"],
        3
    );
}

#[test]
fn repeat_presets_cover_month_end_dst_and_completion_after_until() {
    use serde_json::json;
    use tf_scratch::db::{task_actions::TaskDateEdit as DateEdit, task_repeat::RepeatEdit};
    for (anchor, completion, frequency, mode, weekdays, end, expected) in [
        (
            "2026-01-31T14:00:00Z",
            "2026-02-12T14:00:00Z",
            "MONTHLY",
            "Regularly",
            vec![],
            json!({"kind":"never"}),
            Some("2026-03-31T13:00:00+00:00"),
        ),
        (
            "2026-03-03T14:00:00Z",
            "2026-03-09T14:00:00Z",
            "WEEKLY",
            "FromCompletion",
            vec!["WE"],
            json!({"kind":"never"}),
            Some("2026-03-11T14:00:00+00:00"),
        ),
        (
            "2026-03-07T14:00:00Z",
            "2026-03-07T14:00:00Z",
            "DAILY",
            "Regularly",
            vec![],
            json!({"kind":"on_date","date":"2026-03-08"}),
            Some("2026-03-08T13:00:00+00:00"),
        ),
        (
            "2026-03-03T14:00:00Z",
            "2026-03-09T14:00:00Z",
            "DAILY",
            "FromCompletion",
            vec![],
            json!({"kind":"on_date","date":"2026-03-05"}),
            None,
        ),
    ] {
        let mut db = Db::connect(":memory:").unwrap();
        let zone = chrono_tz::America::New_York;
        let task = db.capture("Review", Some(anchor.parse().unwrap())).unwrap();
        let uuid = db.get_task(task).unwrap().uuid.parse().unwrap();
        let at = completion.parse().unwrap();
        let repeat = serde_json::from_value(json!({"kind":"set", "settings":{
            "frequency":frequency,"interval":1,"mode":mode,"based_on":"Due","weekdays":weekdays,"end":end
        }})).unwrap();
        let keep = || [DateEdit::Keep, DateEdit::Keep];
        db.edit_task_with_repeat(uuid, "Review", keep(), zone, repeat)
            .unwrap();
        let preview = db
            .preview_task_repeat(uuid, keep(), zone, RepeatEdit::Keep, at)
            .unwrap();
        assert_eq!(
            preview
                .and_then(|dates| dates[0])
                .map(|date| date.to_rfc3339())
                .as_deref(),
            expected
        );
        let successor = db.complete_uuid(uuid, at).unwrap();
        assert_eq!(
            successor
                .and_then(|id| db.get_task(id).unwrap().due)
                .map(|date| date.to_rfc3339())
                .as_deref(),
            expected
        );
    }
}

#[test]
fn outline_explains_sequences_and_undo_restores_nested_availability() {
    use tf_scratch::db::task_actions::CompletionSettings;
    let mut db = Db::connect(":memory:").unwrap();
    let project = db.create_project("Wedding", None, 0).unwrap();
    db.set_project_completion(
        project,
        CompletionSettings {
            approach: CompletionApproach::Sequential,
            complete_with_last: false,
        },
    )
    .unwrap();
    let at = "2026-12-10T15:00:00Z".parse().unwrap();
    let group = db.capture_under(project, None, "Book venue", None).unwrap();
    let invitations = db
        .capture_under(project, None, "Send invitations", None)
        .unwrap();
    let call = db
        .capture_under(project, Some(group), "Call venue", None)
        .unwrap();
    let pay = db
        .capture_under(project, Some(group), "Pay deposit", None)
        .unwrap();
    let wrong_project = db.create_project("Other", None, 0).unwrap();
    assert!(
        db.capture_under(wrong_project, Some(group), "Wrong parent", None)
            .is_err()
    );
    assert!(
        !db.move_task_to_position(group, project, Some(call), None)
            .unwrap()
    );

    let mut parent = db.get_task(group).unwrap();
    parent.completion_approach = CompletionApproach::Sequential;
    db.update_task_details(&parent).unwrap();
    let eligibility = |db: &Db, id| {
        db.project_outline(project, at)
            .unwrap()
            .into_iter()
            .find(|row| row.task.unique_id == id)
            .map(|row| (row.reason, row.blocker))
            .unwrap()
    };
    assert_eq!(
        eligibility(&db, invitations),
        (Some("sequence".into()), Some("Book venue".into()))
    );
    assert_eq!(
        eligibility(&db, pay),
        (Some("sequence".into()), Some("Call venue".into()))
    );
    assert_eq!(eligibility(&db, call), (None, None));
    assert!(
        db.complete_outline_task(parent.uuid.parse().unwrap(), at)
            .is_err()
    );
    for id in [call, pay, group] {
        db.complete_outline_task(db.get_task(id).unwrap().uuid.parse().unwrap(), at)
            .unwrap();
    }
    assert_eq!(eligibility(&db, invitations), (None, None));
    assert!(db.undo().unwrap());
    assert_eq!(eligibility(&db, invitations).0.as_deref(), Some("sequence"));
    assert!(db.undo().unwrap());
    assert!(db.outdent_task(pay).unwrap());
    let outdented = db.get_task(pay).unwrap();
    assert_eq!((outdented.parent_id, outdented.sort_order), (None, 1));
    assert!(db.undo().unwrap());
    assert_eq!(db.get_task(pay).unwrap().parent_id, Some(group));

    assert!(
        db.move_task_to_position(group, wrong_project, None, None)
            .unwrap()
    );
    assert_eq!(db.get_task(pay).unwrap().project_id, wrong_project);
    assert!(db.undo().unwrap());
    assert_eq!(db.get_task(pay).unwrap().project_id, project);
}

#[test]
fn outline_keeps_deferred_and_finished_branches_visible() {
    use tf_scratch::db::task_actions::{CompletionSettings, TaskDateEdit};
    let mut db = Db::connect(":memory:").unwrap();
    let project = db.create_project("Test", None, 0).unwrap();
    db.set_project_completion(
        project,
        CompletionSettings {
            approach: CompletionApproach::Sequential,
            complete_with_last: false,
        },
    )
    .unwrap();
    let first = db.capture_under(project, None, "Wait", None).unwrap();
    let next = db.capture_under(project, None, "Later", None).unwrap();
    let child = db
        .capture_under(project, Some(first), "Child", None)
        .unwrap();
    let at = "2026-12-10T15:00:00Z".parse().unwrap();
    let uuid = db.get_task(first).unwrap().uuid.parse().unwrap();
    db.edit_task(
        uuid,
        "Wait",
        TaskDateEdit::Keep,
        TaskDateEdit::Set {
            local: "2026-12-11 10:00".into(),
        },
    )
    .unwrap();
    let outline_row = |db: &Db, id| {
        db.project_outline(project, at)
            .unwrap()
            .into_iter()
            .find(|row| row.task.unique_id == id)
            .unwrap()
    };
    let reason = |db: &Db, id| outline_row(db, id).reason;
    assert_eq!(reason(&db, child).as_deref(), Some("deferred"));
    assert_eq!(
        outline_row(&db, child).deferred_until,
        db.get_task(first).unwrap().deferred
    );
    assert_eq!(reason(&db, next).as_deref(), Some("sequence"));
    let next_uuid = db.get_task(next).unwrap().uuid.parse().unwrap();
    db.edit_task(
        next_uuid,
        "Later",
        TaskDateEdit::Keep,
        TaskDateEdit::Set { local: "2026-12-09 10:00".into() },
    )
    .unwrap();
    assert_eq!(reason(&db, next).as_deref(), Some("sequence"));
    assert_eq!(
        outline_row(&db, next).deferred_until,
        db.get_task(next).unwrap().deferred
    );
    db.set_project_completion(
        project,
        CompletionSettings {
            approach: CompletionApproach::Parallel,
            complete_with_last: false,
        },
    )
    .unwrap();
    assert_eq!(reason(&db, next), None);
    db.complete_uuid(uuid, at).unwrap(); // Legacy clients could complete a parent first.
    assert_eq!(reason(&db, first).as_deref(), Some("inactive"));
    assert_eq!(reason(&db, child).as_deref(), Some("inactive"));
}

#[test]
fn undo_removes_the_repeating_parent_successor_subtree() {
    use tf_scratch::db::task_actions::TaskDateEdit;
    let mut db = Db::connect(":memory:").unwrap();
    let due = "2026-12-10T15:00:00Z".parse().unwrap();
    let parent = db.capture("Review", Some(due)).unwrap();
    let child = db
        .capture_under(1, Some(parent), "Check notes", None)
        .unwrap();
    let uuid = db.get_task(parent).unwrap().uuid.parse().unwrap();
    let repeat = serde_json::from_value(serde_json::json!({
        "kind": "set", "settings": {
            "frequency": "DAILY", "interval": 1, "mode": "Regularly",
            "based_on": "Due", "weekdays": [], "end": {"kind": "never"}
        }
    }))
    .unwrap();
    db.edit_task_with_repeat(
        uuid,
        "Review",
        [TaskDateEdit::Keep, TaskDateEdit::Keep],
        chrono_tz::UTC,
        repeat,
    )
    .unwrap();
    db.complete_outline_task(db.get_task(child).unwrap().uuid.parse().unwrap(), due)
        .unwrap();
    let successor = db.complete_outline_task(uuid, due).unwrap().unwrap();
    assert_eq!(db.list_tasks(1, Some(successor)).unwrap().len(), 1);
    assert!(db.undo().unwrap());
    assert!(db.list_tasks(1, Some(successor)).unwrap().is_empty());
    assert!(matches!(
        db.get_task(parent).unwrap().status,
        Status::Active
    ));
}

#[test]
fn workspace_sidebar_moves_between_mixed_siblings_and_undoes_atomically() {
    use tf_scratch::db::sidebar::SidebarDestination::{Inside, Relative};
    let mut db = Db::connect(":memory:").unwrap();
    let work = db.create_folder_at("Work", None, None).unwrap();
    let events = db.create_folder_at("Events", Some(work), None).unwrap();
    let wedding = db.create_project_at("Wedding", Some(events), None).unwrap();
    let home = db.create_project_at("Home", None, None).unwrap();
    let misc = db.create_folder_at("Misc", Some(work), None).unwrap();
    let work_row = db
        .workspace_sidebar()
        .unwrap()
        .into_iter()
        .find(|row| row.folder == Some(work))
        .unwrap();
    let misc_row = db
        .workspace_sidebar()
        .unwrap()
        .into_iter()
        .find(|row| row.folder == Some(misc))
        .unwrap();
    let home_row = db
        .workspace_sidebar()
        .unwrap()
        .into_iter()
        .find(|row| row.project == Some(home))
        .unwrap();
    let wedding_row = db
        .workspace_sidebar()
        .unwrap()
        .into_iter()
        .find(|row| row.project == Some(wedding))
        .unwrap();
    let original = || {
        [
            "Work",
            "Work / Events",
            "Work / Events / Wedding",
            "Work / Misc",
            "Home",
        ]
    };
    let paths = |db: &Db| {
        db.workspace_sidebar()
            .unwrap()
            .into_iter()
            .map(|row| row.path)
            .collect::<Vec<_>>()
    };
    assert_eq!(paths(&db), original());
    assert!(
        db.move_sidebar_item(
            work_row.id,
            Inside {
                folder: Some(events)
            }
        )
        .is_err()
    );
    assert_eq!(paths(&db), original());
    db.move_sidebar_item(
        home_row.id,
        Relative {
            anchor: misc_row.id,
            after: false,
        },
    )
    .unwrap();
    assert_eq!(
        paths(&db),
        [
            "Work",
            "Work / Events",
            "Work / Events / Wedding",
            "Work / Home",
            "Work / Misc"
        ]
    );
    db.move_sidebar_item(
        wedding_row.id,
        Relative {
            anchor: home_row.id,
            after: true,
        },
    )
    .unwrap();
    assert_eq!(
        paths(&db),
        [
            "Work",
            "Work / Events",
            "Work / Home",
            "Work / Wedding",
            "Work / Misc"
        ]
    );
    db.move_sidebar_item(
        misc_row.id,
        Relative {
            anchor: home_row.id,
            after: true,
        },
    )
    .unwrap();
    assert_eq!(
        paths(&db),
        [
            "Work",
            "Work / Events",
            "Work / Home",
            "Work / Misc",
            "Work / Wedding"
        ]
    );
    assert!(db.undo().unwrap());
    assert!(db.undo().unwrap());
    assert!(db.undo().unwrap());
    assert_eq!(paths(&db), original());
}

#[test]
fn upgrading_keeps_legacy_assignments_and_tag_edits_persist_and_undo() {
    let path = std::env::temp_dir().join(uuid::Uuid::new_v4().to_string());
    let conn = rusqlite::Connection::open(&path).unwrap();
    conn.execute_batch(include_str!("../db/migrations/001.sql"))
        .unwrap();
    conn.execute_batch(include_str!("../db/migrations/002.sql"))
        .unwrap();
    conn.execute_batch(
        "PRAGMA user_version=2;
        INSERT INTO contexts(name) VALUES('Errands');
        INSERT INTO tasks(name,sortOrder,completeWithLast,contextId)
        SELECT 'Pick up order',0,0,uniqueId FROM contexts WHERE name='Errands';",
    )
    .unwrap();
    drop(conn);
    let mut db = Db::connect(&path).unwrap();
    let task = db.list_tasks(1, None).unwrap().remove(0);
    let original = db.task_tags(task.unique_id).unwrap();
    assert_eq!(original, vec![task.context_id.unwrap()]);
    let phone = db.create_context("Phone", None).unwrap();
    let mut tags = original.clone();
    tags.push(phone);
    db.edit_tagged_task(
        task.uuid.parse().unwrap(),
        "Pick up order",
        Default::default(),
        chrono_tz::UTC,
        Default::default(),
        None,
        Some(tags.clone()),
    )
    .unwrap();
    drop(db);
    let mut db = Db::connect(&path).unwrap();
    assert_eq!(db.task_tags(task.unique_id).unwrap(), tags);
    db.undo().unwrap();
    assert_eq!(db.task_tags(task.unique_id).unwrap(), original);
    drop(db);
    std::fs::remove_file(path).unwrap();
}

#[test]
fn legacy_inbox_context_is_hidden_but_user_named_inbox_tags_survive() {
    let conn = rusqlite::Connection::open_in_memory().unwrap();
    conn.execute_batch(include_str!("../db/migrations/001.sql"))
        .unwrap();
    conn.execute_batch(include_str!("../db/migrations/002.sql"))
        .unwrap();
    conn.execute_batch(include_str!("../db/migrations/003.sql"))
        .unwrap();
    conn.execute_batch(include_str!("../db/migrations/004.sql"))
        .unwrap();
    conn.execute_batch(
        "PRAGMA user_version=4;
        INSERT INTO tasks(name,sortOrder,contextId,completeWithLast)
        SELECT 'Old capture',0,uniqueId,0 FROM contexts WHERE name='Inbox';
        INSERT INTO task_tags(taskId,contextId) SELECT uniqueId,contextId FROM tasks WHERE name='Old capture';",
    )
    .unwrap();
    let mut db = Db::new(conn).unwrap();
    let task = db.list_tasks(1, None).unwrap().pop().unwrap();
    assert!(db.contexts().unwrap().is_empty());
    assert!(db.task_tags(task.unique_id).unwrap().is_empty());
    let personal = db.create_context("Inbox", None).unwrap();
    assert_eq!(db.contexts().unwrap()[0].id, personal);
    assert!(db.task_tags(task.unique_id).unwrap().is_empty());
}

#[test]
fn flag_edits_are_idempotent_and_undoable() {
    let mut db = Db::connect(":memory:").unwrap();
    let task = db.capture("Flag this", None).unwrap();
    let uuid = db.get_task(task).unwrap().uuid.parse().unwrap();
    db.set_task_flag(uuid, true).unwrap();
    db.set_task_flag(uuid, true).unwrap();
    assert!(db.get_task(task).unwrap().flagged);
    db.undo().unwrap();
    assert!(!db.get_task(task).unwrap().flagged);
}

#[test]
fn search_matches_literal_unicode_names_across_nested_projects() {
    let mut db = Db::connect(":memory:").unwrap();
    let first = db.capture("Étude 100%_ready", None).unwrap();
    let project = db.create_project("School", None, 0).unwrap();
    let parent = db.capture_in_project(project, "Group", None).unwrap();
    db.capture_under(project, Some(parent), "Étude 100%_ready", None)
        .unwrap();
    db.capture("Etude 100xXready", None).unwrap();
    let now = chrono::Utc::now();
    assert_eq!(db.search_tasks("étude 100%_", now).unwrap().len(), 2);
    assert_eq!(db.search_tasks("%_", now).unwrap().len(), 2);
    assert!(db.search_tasks("   ", now).unwrap().is_empty());
    db.complete_outline_task(db.get_task(first).unwrap().uuid.parse().unwrap(), now)
        .unwrap();
    assert_eq!(db.search_tasks("ÉTUDE", now).unwrap().len(), 1);
    db.undo().unwrap();
    assert_eq!(db.search_tasks("ÉTUDE", now).unwrap().len(), 2);
}

#[test]
fn redo_survives_reopen_and_a_new_edit_clears_the_remaining_branch() {
    let path = std::env::temp_dir().join(uuid::Uuid::new_v4().to_string());
    let mut db = Db::connect(&path).unwrap();
    db.capture("A", None).unwrap();
    db.capture("B", None).unwrap();
    assert!(db.undo().unwrap());
    assert!(db.undo().unwrap());
    drop(db);
    let mut db = Db::connect(&path).unwrap();
    assert!(db.redo().unwrap());
    assert_eq!(db.list_tasks(1, None).unwrap()[0].name, "A");
    assert!(db.can_redo().unwrap());
    assert!(db.redo().unwrap());
    let b = db.list_tasks(1, None).unwrap().pop().unwrap();
    assert_eq!(b.name, "B");
    assert!(db.undo().unwrap());
    db.capture("C", None).unwrap();
    assert!(!db.redo().unwrap());
    drop(db);
    std::fs::remove_file(path).unwrap();
}

#[test]
fn redo_respects_remote_edits_to_an_undone_task() {
    use tf_scratch::db::journal::Entry;
    let mut a = Db::connect(":memory:").unwrap();
    let mut b = Db::connect(":memory:").unwrap();
    let key = a.capture("Review", None).unwrap();
    let uuid = a.get_task(key).unwrap().uuid.parse().unwrap();
    a.set_task_flag(uuid, true).unwrap();
    a.undo().unwrap();
    let mut cursor = 0;
    for action in a.pending_actions().unwrap() {
        cursor += 1;
        let entry = Entry { cursor, action };
        a.accept_entry(&entry).unwrap();
        b.accept_entry(&entry).unwrap();
    }
    use tf_scratch::db::task_actions::TaskDateEdit;
    b.edit_task(uuid, "Remote name", TaskDateEdit::Keep, TaskDateEdit::Keep)
        .unwrap();
    a.accept_entry(&Entry {
        cursor: cursor + 1,
        action: b.pending_actions().unwrap().remove(0),
    })
    .unwrap();
    assert!(a.redo().is_err());
    let current = a.get_task(key).unwrap();
    assert_eq!(current.name, "Remote name");
    assert!(!current.flagged);
}

#[test]
fn dropping_a_group_and_completing_its_project_round_trip_through_redo() {
    let mut db = Db::connect(":memory:").unwrap();
    let p = db.create_project("Plan", None, 0).unwrap();
    let group = db.capture_in_project(p, "Group", None).unwrap();
    let child = db.capture_under(p, Some(group), "Child", None).unwrap();
    let other = db.capture_in_project(p, "Other", None).unwrap();
    let now = chrono::Utc::now();
    db.drop_outline_task(db.get_task(group).unwrap().uuid.parse().unwrap(), now)
        .unwrap();
    assert!(matches!(
        db.get_task(child).unwrap().status,
        Status::Dropped
    ));
    db.undo().unwrap();
    assert!(matches!(db.get_task(child).unwrap().status, Status::Active));
    db.redo().unwrap();
    db.complete_project(p, now).unwrap();
    assert!(matches!(
        db.get_task(child).unwrap().status,
        Status::Dropped
    ));
    assert!(matches!(
        db.get_task(other).unwrap().status,
        Status::Completed
    ));
    db.undo().unwrap();
    assert_eq!(db.get_project(p).unwrap().status, "Active");
    assert!(matches!(db.get_task(other).unwrap().status, Status::Active));
    db.redo().unwrap();
    assert_eq!(db.get_project(p).unwrap().status, "Completed");
}

#[test]
fn deleting_task_tree_closes_gap_and_undo_restores_descendants_and_names() {
    let mut db = Db::connect(":memory:").unwrap();
    db.capture("First", None).unwrap();
    let root = db.capture("Group", None).unwrap();
    let child = db.capture_under(1, Some(root), "Child", None).unwrap();
    let leaf = db.capture_under(1, Some(child), "Leaf", None).unwrap();
    db.finish_task(leaf, Status::Dropped, chrono::Utc::now())
        .unwrap();
    let after = db.capture("After", None).unwrap();
    let id = db.get_task(root).unwrap().uuid.parse().unwrap();
    db.rename_task(id, "  New group ").unwrap();
    db.delete_task_tree(id).unwrap();
    assert_eq!(db.get_task(after).unwrap().sort_order, 1);
    assert!(db.task_history().unwrap().is_empty());
    db.undo().unwrap();
    let restored = db
        .list_tasks(1, None)
        .unwrap()
        .into_iter()
        .find(|t| t.name == "New group")
        .unwrap();
    let restored_child = db
        .list_tasks(1, Some(restored.unique_id))
        .unwrap()
        .pop()
        .unwrap();
    assert_eq!(restored_child.name, "Child");
    assert!(matches!(
        db.list_tasks(1, Some(restored_child.unique_id)).unwrap()[0].status,
        Status::Dropped
    ));
    assert_eq!(db.get_task(after).unwrap().sort_order, 2);
    db.redo().unwrap();
    assert!(db.task_history().unwrap().is_empty());
}

#[test]
fn reviews_use_calendar_days_and_survive_undo_redo() {
    let mut db = Db::connect(":memory:").unwrap();
    let id = db.create_project("Garden", None, 0).unwrap();
    let today = "2026-03-07".parse().unwrap();
    assert_eq!(db.project_reviews(today).unwrap()[0]["due"], true);
    db.review_project(id, 3, true, today).unwrap();
    let row = &db.project_reviews(today).unwrap()[0];
    assert_eq!(row["next"], "2026-03-10");
    assert_eq!(row["last"], "2026-03-07");
    assert!(db.undo().unwrap());
    assert_eq!(
        db.project_reviews(today).unwrap()[0]["last"],
        serde_json::Value::Null
    );
    assert!(db.redo().unwrap());
    db.review_project(id, 5, false, today).unwrap();
    assert_eq!(db.project_reviews(today).unwrap()[0]["next"], "2026-03-12");
}

#[test]
fn adding_a_tag_to_an_existing_task_is_atomic_and_undoable() {
    let mut db = Db::connect(":memory:").unwrap();
    let id = db.capture("Compare prices", None).unwrap();
    let uuid = db.get_task(id).unwrap().uuid.parse().unwrap();
    assert!(db.add_task_tag(uuid::Uuid::new_v4(), "Unassigned").is_err());
    assert!(db.contexts().unwrap().is_empty());

    db.add_task_tag(uuid, "  Research  ").unwrap();
    let tag = db.contexts().unwrap().pop().unwrap();
    assert_eq!(tag.name, "Research");
    assert_eq!(db.task_tags(id).unwrap(), vec![tag.id]);
    db.add_task_tag(uuid, "research").unwrap();
    assert_eq!(db.contexts().unwrap().len(), 1);

    assert!(db.undo().unwrap());
    assert!(db.get_task(id).is_ok());
    assert!(db.contexts().unwrap().is_empty());
    assert!(db.task_tags(id).unwrap().is_empty());
    assert!(db.redo().unwrap());
    assert_eq!(db.task_tags(id).unwrap(), vec![db.contexts().unwrap()[0].id]);
}

#[test]
fn quick_entry_and_tag_tree_changes_are_atomic() {
    use tf_scratch::db::task_actions::TaskDateEdit;
    let mut db = Db::connect(":memory:").unwrap();
    let a = db.create_context("Shop", None).unwrap();
    let b = db.create_context("Market", Some(a)).unwrap();
    assert!(db.move_tag(a, Some(b)).is_err());
    db.move_tag(b, None).unwrap();
    let dates = || {
        [
            TaskDateEdit::Set {
                local: "2026-06-10 09:00".into(),
            },
            TaskDateEdit::Keep,
        ]
    };
    let zone = "America/New_York".parse().unwrap();
    assert!(
        db.quick_entry("Rollback", 1, vec![a, -1], dates(), zone)
            .is_err()
    );
    let id = db
        .quick_entry("Market list", 1, vec![b], dates(), zone)
        .unwrap();
    let task = db.get_task(id).unwrap();
    assert_eq!(task.sort_order, 0);
    assert_eq!(task.due.unwrap().to_rfc3339(), "2026-06-10T13:00:00+00:00");
    assert!(db.delete_context(b).is_err());
    assert!(db.undo().unwrap());
    assert!(db.get_task(id).is_err());
}

#[test]
fn editing_project_repetition_previews_and_copies_the_review_schedule() {
    use tf_scratch::db::{
        task_actions::{CompletionSettings, TaskDateEdit},
        task_repeat::RepeatEdit,
    };
    let mut db = Db::connect(":memory:").unwrap();
    let id = db.create_project("Weekly reset", None, 0).unwrap();
    db.capture_under(id, None, "Clear inbox", None).unwrap();
    let today = "2026-06-01".parse().unwrap();
    db.review_project(id, 14, true, today).unwrap();
    let patch = serde_json::from_value(serde_json::json!({"kind":"set","settings":{
        "frequency":"WEEKLY","interval":1,"mode":"Regularly","based_on":"Due","weekdays":[],
        "end":{"kind":"never"}}}))
    .unwrap();
    let zone = "America/New_York".parse().unwrap();
    let keep = || [TaskDateEdit::Keep, TaskDateEdit::Keep];
    db.edit_project(
        id,
        "Weekly reset",
        [
            TaskDateEdit::Set {
                local: "2026-06-01 09:00".into(),
            },
            TaskDateEdit::Keep,
        ],
        zone,
        CompletionSettings {
            approach: CompletionApproach::Parallel,
            complete_with_last: false,
        },
        patch,
    )
    .unwrap();
    let at = "2026-06-01T13:05:00Z".parse().unwrap();
    let preview = db
        .preview_project_repeat(id, keep(), zone, RepeatEdit::Keep, at)
        .unwrap()
        .unwrap();
    db.complete_project(id, at).unwrap();
    let next = db.workspace_projects().unwrap()[0].0;
    assert_ne!(next, id);
    assert_eq!(db.get_project(next).unwrap().due, preview[0]);
    assert_eq!(db.project_reviews(today).unwrap()[0]["days"], 14);
    assert_eq!(db.project_outline(next, at).unwrap().len(), 1);
    assert!(db.undo().unwrap());
    assert_eq!(db.workspace_projects().unwrap()[0].0, id);
}

#[test]
fn manual_tag_order_moves_branches_and_preserves_history() {
    let mut db = Db::connect(":memory:").unwrap();
    let a = db.create_context("Home", None).unwrap();
    let b = db.create_context("Work", None).unwrap();
    let c = db.create_context("Calls", Some(b)).unwrap();
    let d = db.create_context("Desk", Some(b)).unwrap();
    let order = |db: &Db| {
        db.contexts()
            .unwrap()
            .into_iter()
            .map(|t| t.id)
            .collect::<Vec<_>>()
    };
    db.reorder_tag(d, c, false).unwrap();
    db.reorder_tag(b, a, false).unwrap();
    assert_eq!(order(&db), vec![b, d, c, a]);
    assert!(db.undo().unwrap());
    assert_eq!(order(&db), vec![a, b, d, c]);
    assert!(db.redo().unwrap());
    db.reorder_tag(c, a, true).unwrap();
    assert_eq!(order(&db), vec![b, d, c, a]);
    db.move_tag(d, None).unwrap();
    let e = db.create_context("Archive", None).unwrap();
    assert_eq!(order(&db), vec![b, c, a, d, e]);
}
