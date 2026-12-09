-- Run once after loading gtd_db_v4.sql into an empty SQLite database.
-- Dates in project and task rows are UTC. The sample RRULE DTSTART values
-- use UTC too, so they can be read without a separate time-zone setting.
PRAGMA foreign_keys = ON;
SAVEPOINT sample_project_seed;

-- Keep the generated IDs so the example does not depend on insertion order
-- or assume that Inbox is the only existing project.
CREATE TEMP TABLE sample_ids (label TEXT PRIMARY KEY, id INTEGER NOT NULL);

INSERT INTO contexts (name) VALUES ('@Home');
INSERT INTO sample_ids VALUES ('home', last_insert_rowid());
INSERT INTO contexts (name) VALUES ('@Computer');
INSERT INTO sample_ids VALUES ('computer', last_insert_rowid());
INSERT INTO contexts (name) VALUES ('@Errands');
INSERT INTO sample_ids VALUES ('errands', last_insert_rowid());

INSERT INTO projects (name, completionApproach, completeWithLast)
SELECT 'Sample: Household upkeep', 'Parallel', defaultCompleteWithLast
FROM app_config WHERE uniqueId = 1;
INSERT INTO sample_ids VALUES ('project', last_insert_rowid());
INSERT INTO sidebar_items (projectId, sortOrder)
SELECT id, (SELECT COUNT(*) FROM sidebar_items WHERE parentFolderId IS NULL)
FROM sample_ids WHERE label = 'project';

-- Two recurring top-level tasks in a parallel project.
INSERT INTO tasks
    (name, projectId, contextId, sortOrder, [deferred], due, completeWithLast)
SELECT 'Water plants', p.id, h.id, 0,
       '2026-11-03 13:00:00', '2026-11-03 15:00:00', c.defaultCompleteWithLast
FROM sample_ids AS p, sample_ids AS h, app_config AS c
WHERE p.label = 'project' AND h.label = 'home' AND c.uniqueId = 1;
INSERT INTO repeat_schedules
    (taskId, dtstart, rrule, scheduleMode, basedOnDate)
VALUES
    (last_insert_rowid(), 'DTSTART:20261103T150000Z',
     'FREQ=WEEKLY;BYDAY=TU,FR', 'Regularly', 'Due');

INSERT INTO tasks
    (name, projectId, contextId, sortOrder, [deferred], due, completeWithLast)
SELECT 'Inspect air filter', p.id, h.id, 1,
       '2026-11-27 14:00:00', '2026-11-27 17:00:00', c.defaultCompleteWithLast
FROM sample_ids AS p, sample_ids AS h, app_config AS c
WHERE p.label = 'project' AND h.label = 'home' AND c.uniqueId = 1;
INSERT INTO repeat_schedules
    (taskId, dtstart, rrule, scheduleMode, basedOnDate, remainingCompletions)
VALUES
    (last_insert_rowid(), 'DTSTART:20261127T140000Z',
     'FREQ=MONTHLY;INTERVAL=3;BYDAY=-1FR', 'FromCompletion', 'Deferred', 3);

-- A third top-level task whose children must be done in order.
INSERT INTO tasks
    (name, projectId, contextId, sortOrder, due,
     completionApproach, completeWithLast)
SELECT 'Prepare guest room', p.id, h.id, 2, '2026-11-07 18:00:00',
       'Sequential', c.defaultCompleteWithLast
FROM sample_ids AS p, sample_ids AS h, app_config AS c
WHERE p.label = 'project' AND h.label = 'home' AND c.uniqueId = 1;
INSERT INTO sample_ids VALUES ('guest_room', last_insert_rowid());

INSERT INTO tasks
    (name, projectId, parentId, contextId, sortOrder,
     [deferred], due, completeWithLast)
SELECT 'Order fresh sheets', p.id, g.id, pc.id, 0,
       '2026-11-02 13:00:00', '2026-11-04 18:00:00', c.defaultCompleteWithLast
FROM sample_ids AS p, sample_ids AS g, sample_ids AS pc, app_config AS c
WHERE p.label = 'project' AND g.label = 'guest_room'
  AND pc.label = 'computer' AND c.uniqueId = 1;

INSERT INTO tasks
    (name, projectId, parentId, contextId, sortOrder,
     [deferred], due, completeWithLast)
SELECT 'Pick up groceries', p.id, g.id, e.id, 1,
       '2026-11-05 13:00:00', '2026-11-06 18:00:00', c.defaultCompleteWithLast
FROM sample_ids AS p, sample_ids AS g, sample_ids AS e, app_config AS c
WHERE p.label = 'project' AND g.label = 'guest_room'
  AND e.label = 'errands' AND c.uniqueId = 1;

INSERT INTO tasks
    (name, projectId, parentId, contextId, sortOrder, due, completeWithLast)
SELECT 'Make guest bed', p.id, g.id, h.id, 2,
       '2026-11-07 17:00:00', c.defaultCompleteWithLast
FROM sample_ids AS p, sample_ids AS g, sample_ids AS h, app_config AS c
WHERE p.label = 'project' AND g.label = 'guest_room'
  AND h.label = 'home' AND c.uniqueId = 1;

DROP TABLE sample_ids;
RELEASE SAVEPOINT sample_project_seed;
