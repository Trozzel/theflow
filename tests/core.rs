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
