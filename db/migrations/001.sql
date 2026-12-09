

-- The application reads these defaults when creating projects or tasks.
-- Changing timeZone changes the interpretation of new local dates and display;
-- it does not change stored instants or existing repeat rules' DTSTART zones.
CREATE TABLE app_config (
    uniqueId                INTEGER PRIMARY KEY CHECK (uniqueId = 1),
    defaultCompleteWithLast INTEGER NOT NULL DEFAULT 0
                                    CHECK (defaultCompleteWithLast IN (0, 1)),
    timeZone                TEXT NOT NULL DEFAULT 'UTC'
                                    CHECK (length(trim(timeZone)) > 0)
);
INSERT INTO app_config (uniqueId) VALUES (1);

-- Table: contexts
CREATE TABLE contexts (
    uuid TEXT NOT NULL UNIQUE DEFAULT (
        lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' ||
        substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',(random() & 3)+1,1) ||
        substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))
    ),
    uniqueId INTEGER PRIMARY KEY ASC AUTOINCREMENT
                     UNIQUE
                     NOT NULL,
    name     TEXT    NOT NULL,
    parentId INTEGER DEFAULT NULL
                     REFERENCES contexts (uniqueId) ON UPDATE CASCADE
                                                    ON DELETE SET DEFAULT,
    status   TEXT    NOT NULL
                     DEFAULT Active
                     CONSTRAINT contextsStatus CHECK (status = "Active" OR
                                                      status = "OnHold" OR
                                                      status = "Dropped"),
    created  TEXT    DEFAULT (strftime('%Y-%m-%dT%H:%M:%SZ', 'now'))
                     NOT NULL
                     CHECK (datetime(created) IS NOT NULL
                            AND created = strftime('%Y-%m-%dT%H:%M:%SZ', created)),
    modified TEXT    DEFAULT (strftime('%Y-%m-%dT%H:%M:%SZ', 'now'))
                     NOT NULL
                     CHECK (datetime(modified) IS NOT NULL
                            AND modified = strftime('%Y-%m-%dT%H:%M:%SZ', modified))
);

-- Table: folders
CREATE TABLE folders (
    uuid TEXT NOT NULL UNIQUE DEFAULT (
        lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' ||
        substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',(random() & 3)+1,1) ||
        substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))
    ),
    uniqueId INTEGER PRIMARY KEY ASC AUTOINCREMENT
                     UNIQUE
                     NOT NULL,
    name     TEXT    NOT NULL,
    status   TEXT    NOT NULL
                     DEFAULT Active
                     CONSTRAINT foldersStatus CHECK (status = "Active" OR
                                                     status = "Dropped"),
    created  TEXT    DEFAULT (strftime('%Y-%m-%dT%H:%M:%SZ', 'now'))
                     NOT NULL
                     CHECK (datetime(created) IS NOT NULL
                            AND created = strftime('%Y-%m-%dT%H:%M:%SZ', created)),
    modified TEXT    DEFAULT (strftime('%Y-%m-%dT%H:%M:%SZ', 'now'))
                     NOT NULL
                     CHECK (datetime(modified) IS NOT NULL
                            AND modified = strftime('%Y-%m-%dT%H:%M:%SZ', modified))
);

-- Table: projects
CREATE TABLE projects (
    uuid TEXT NOT NULL UNIQUE DEFAULT (
        lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' ||
        substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',(random() & 3)+1,1) ||
        substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))
    ),
    uniqueId         INTEGER   PRIMARY KEY ASC AUTOINCREMENT
                               UNIQUE
                               NOT NULL,
    name             TEXT      NOT NULL,
    status           TEXT      NOT NULL
                               DEFAULT Active
                               CONSTRAINT projectsStatus CHECK (status = "Active" OR
                                                                status = "OnHold" OR
                                                                status = "Dropped" OR
                                                                status = "Completed"),
    created          TEXT      DEFAULT (strftime('%Y-%m-%dT%H:%M:%SZ', 'now'))
                               NOT NULL
                               CHECK (datetime(created) IS NOT NULL
                                      AND created = strftime('%Y-%m-%dT%H:%M:%SZ', created)),
    modified         TEXT      DEFAULT (strftime('%Y-%m-%dT%H:%M:%SZ', 'now'))
                               NOT NULL
                               CHECK (datetime(modified) IS NOT NULL
                                      AND modified = strftime('%Y-%m-%dT%H:%M:%SZ', modified)),
    contextId        INTEGER   DEFAULT NULL
                               REFERENCES contexts (uniqueId) ON UPDATE CASCADE
                                                              ON DELETE SET DEFAULT,
    flagged          INTEGER   NOT NULL
                               DEFAULT false
                               CHECK (flagged = 0 OR
                                      flagged = 1),
    [deferred]       TEXT,
    due              TEXT,
    repeatScheduleId INTEGER REFERENCES repeat_schedules (uniqueId)
                                    ON UPDATE CASCADE ON DELETE SET NULL,
    completionApproach TEXT    NOT NULL DEFAULT 'Parallel'
                               CHECK (completionApproach IN ('Parallel', 'Sequential')),
    completeWithLast INTEGER   NOT NULL
                               CHECK (completeWithLast = 0 OR
                                      completeWithLast = 1),
    CHECK ([deferred] IS NULL OR (
        typeof([deferred]) = 'text'
        AND [deferred] GLOB '????-??-??T??:??:??*'
        AND (substr([deferred], -1) = 'Z'
             OR substr([deferred], -6) GLOB '[+-][0-9][0-9]:[0-9][0-9]')
        AND datetime([deferred]) IS NOT NULL
    )),
    CHECK (due IS NULL OR (
        typeof(due) = 'text'
        AND due GLOB '????-??-??T??:??:??*'
        AND (substr(due, -1) = 'Z'
             OR substr(due, -6) GLOB '[+-][0-9][0-9]:[0-9][0-9]')
        AND datetime(due) IS NOT NULL
    ))
);

CREATE TRIGGER inbox_project_no_delete
BEFORE DELETE ON projects WHEN OLD.uniqueId = 1
BEGIN
    SELECT RAISE(ABORT, 'Inbox project cannot be deleted');
END;

-- A sidebar item owns the parent and position of exactly one folder or
-- project. NULL parentFolderId is the Projects root. The owner row is created
-- first, then its sidebar item, in the same transaction. Deleting an owner
-- cascades to its sidebar item; a folder with children cannot be deleted.
CREATE TABLE sidebar_items (
    uuid TEXT NOT NULL UNIQUE DEFAULT (
        lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' ||
        substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',(random() & 3)+1,1) ||
        substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))
    ),
    uniqueId       INTEGER PRIMARY KEY,
    parentFolderId INTEGER REFERENCES folders (uniqueId) ON UPDATE CASCADE
                                                           ON DELETE RESTRICT,
    folderId       INTEGER UNIQUE REFERENCES folders (uniqueId) ON UPDATE CASCADE
                                                        ON DELETE CASCADE,
    projectId      INTEGER UNIQUE REFERENCES projects (uniqueId) ON UPDATE CASCADE
                                                         ON DELETE CASCADE,
    sortOrder      INTEGER NOT NULL CHECK (sortOrder >= 0),
    CHECK ((folderId IS NOT NULL) <> (projectId IS NOT NULL)),
    CHECK (projectId IS NULL OR projectId <> 1),
    CHECK (folderId IS NULL OR parentFolderId IS NOT folderId)
);

-- The application maintains contiguous 0..n-1 positions per parent folder.
-- No UNIQUE index on sortOrder: sibling shifts have temporary duplicates
-- inside a transaction, as with tasks.sortOrder.
CREATE INDEX sidebar_sibling_order
ON sidebar_items (parentFolderId, sortOrder, uniqueId);


-- Table: tasks
CREATE TABLE tasks (
    uuid TEXT NOT NULL UNIQUE DEFAULT (
        lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' ||
        substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',(random() & 3)+1,1) ||
        substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))
    ),
    uniqueId       INTEGER   PRIMARY KEY ASC AUTOINCREMENT
                             NOT NULL
                             UNIQUE,
    name           TEXT      NOT NULL
                             DEFAULT Task,
    parentId       INTEGER   DEFAULT NULL
                             REFERENCES tasks (uniqueId) ON UPDATE CASCADE
                                                         ON DELETE RESTRICT,
    sortOrder      INTEGER   NOT NULL CHECK (sortOrder >= 0),
    status         TEXT      NOT NULL
                             DEFAULT Active
                             CONSTRAINT tasksStatus CHECK (status = "Active" OR
                                                           status = "Dropped" OR
                                                           status = "Completed"),
    created        TEXT      DEFAULT (strftime('%Y-%m-%dT%H:%M:%SZ', 'now'))
                             NOT NULL
                             CHECK (datetime(created) IS NOT NULL
                                    AND created = strftime('%Y-%m-%dT%H:%M:%SZ', created)),
    modified       TEXT      DEFAULT (strftime('%Y-%m-%dT%H:%M:%SZ', 'now'))
                             NOT NULL
                             CHECK (datetime(modified) IS NOT NULL
                                    AND modified = strftime('%Y-%m-%dT%H:%M:%SZ', modified)),
    contextId      INTEGER   DEFAULT NULL
                             REFERENCES contexts (uniqueId) ON DELETE SET DEFAULT
                                                            ON UPDATE CASCADE,
    projectId      INTEGER   NOT NULL DEFAULT 1
                             REFERENCES projects (uniqueId) ON UPDATE CASCADE
                                                            ON DELETE RESTRICT,
    flagged        INTEGER   NOT NULL
                             DEFAULT false
                             CHECK (flagged = 0 OR
                                    flagged = 1),
    [deferred]     TEXT,
    due            TEXT,
    repeatScheduleId INTEGER REFERENCES repeat_schedules (uniqueId)
                                  ON UPDATE CASCADE ON DELETE SET NULL,
    completionApproach TEXT NOT NULL DEFAULT 'Parallel'
                            CHECK (completionApproach IN ('Parallel', 'Sequential')),
    completeWithLast INTEGER NOT NULL
                             CHECK (completeWithLast IN (0, 1)),
    CHECK ([deferred] IS NULL OR (
        typeof([deferred]) = 'text'
        AND [deferred] GLOB '????-??-??T??:??:??*'
        AND (substr([deferred], -1) = 'Z'
             OR substr([deferred], -6) GLOB '[+-][0-9][0-9]:[0-9][0-9]')
        AND datetime([deferred]) IS NOT NULL
    )),
    CHECK (due IS NULL OR (
        typeof(due) = 'text'
        AND due GLOB '????-??-??T??:??:??*'
        AND (substr(due, -1) = 'Z'
             OR substr(due, -6) GLOB '[+-][0-9][0-9]:[0-9][0-9]')
        AND datetime(due) IS NOT NULL
    ))
);

-- This supports ordered sibling reads and sequential availability queries.
-- Reordering and moving tasks must maintain 0..n-1 within each sibling group.
CREATE INDEX tasks_sibling_order
ON tasks (projectId, parentId, sortOrder, uniqueId);

CREATE INDEX tasks_repeat_schedule ON tasks (repeatScheduleId);
CREATE INDEX projects_repeat_schedule ON projects (repeatScheduleId);

-- One schedule row is shared by the task or project occurrences in a series.
-- A complete RFC 5545 RRuleSet (including DTSTART and RRULE) is stored as one
-- value and parsed/validated in Rust. Regularly keeps its original DTSTART;
-- FromCompletion may replace DTSTART in the stored RRuleSet after completion.
-- scheduleMode and basedOnDate express application behavior outside RFC 5545.
--
-- remainingCompletions is app state: only Completed consumes one; Dropped
-- leaves it unchanged. Zero means the series has finished. RFC COUNT is
-- excluded because it counts scheduled occurrences, including dropped ones.
-- RFC UNTIL expresses End On Date. A NULL remainingCompletions and no UNTIL
-- means Never. Rust validates the RRuleSet and these semantic restrictions.
CREATE TABLE repeat_schedules (
    uuid TEXT NOT NULL UNIQUE DEFAULT (
        lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' ||
        substr(lower(hex(randomblob(2))),2) || '-' || substr('89ab',(random() & 3)+1,1) ||
        substr(lower(hex(randomblob(2))),2) || '-' || lower(hex(randomblob(6)))
    ),
    uniqueId              INTEGER PRIMARY KEY,
    rruleSet              TEXT NOT NULL CHECK (length(trim(rruleSet)) > 0),
    scheduleMode          TEXT NOT NULL
                          CHECK (scheduleMode IN ('Regularly', 'FromCompletion')),
    basedOnDate           TEXT NOT NULL
                          CHECK (basedOnDate IN ('Due', 'Deferred')),
    remainingCompletions  INTEGER CHECK (remainingCompletions >= 0),
    CHECK (instr(upper(rruleSet), 'COUNT=') = 0),
    CHECK (remainingCompletions IS NULL OR instr(upper(rruleSet), 'UNTIL=') = 0)
);

-- An occurrence must have the date selected by its series. A schedule cannot
-- be shared between tasks and projects. Foreign keys reject unknown IDs.
CREATE TRIGGER task_repeat_schedule_insert_guard
BEFORE INSERT ON tasks
WHEN NEW.repeatScheduleId IS NOT NULL AND (
    EXISTS (SELECT 1 FROM projects WHERE repeatScheduleId = NEW.repeatScheduleId)
    OR EXISTS (
        SELECT 1 FROM repeat_schedules AS s
        WHERE s.uniqueId = NEW.repeatScheduleId AND s.remainingCompletions = 0
    )
    OR EXISTS (
        SELECT 1 FROM repeat_schedules AS s
        WHERE s.uniqueId = NEW.repeatScheduleId
          AND ((s.basedOnDate = 'Due' AND NEW.due IS NULL)
            OR (s.basedOnDate = 'Deferred' AND NEW.[deferred] IS NULL))
    )
)
BEGIN
    SELECT RAISE(ABORT, 'invalid task repeat schedule');
END;

CREATE TRIGGER task_repeat_schedule_update_guard
BEFORE UPDATE OF repeatScheduleId, [deferred], due ON tasks
WHEN NEW.repeatScheduleId IS NOT NULL AND (
    EXISTS (SELECT 1 FROM projects WHERE repeatScheduleId = NEW.repeatScheduleId)
    OR (NEW.repeatScheduleId IS NOT OLD.repeatScheduleId AND EXISTS (
        SELECT 1 FROM repeat_schedules AS s
        WHERE s.uniqueId = NEW.repeatScheduleId AND s.remainingCompletions = 0
    ))
    OR EXISTS (
        SELECT 1 FROM repeat_schedules AS s
        WHERE s.uniqueId = NEW.repeatScheduleId
          AND ((s.basedOnDate = 'Due' AND NEW.due IS NULL)
            OR (s.basedOnDate = 'Deferred' AND NEW.[deferred] IS NULL))
    )
)
BEGIN
    SELECT RAISE(ABORT, 'invalid task repeat schedule');
END;

CREATE TRIGGER project_repeat_schedule_insert_guard
BEFORE INSERT ON projects
WHEN NEW.repeatScheduleId IS NOT NULL AND (
    EXISTS (SELECT 1 FROM tasks WHERE repeatScheduleId = NEW.repeatScheduleId)
    OR EXISTS (
        SELECT 1 FROM repeat_schedules AS s
        WHERE s.uniqueId = NEW.repeatScheduleId AND s.remainingCompletions = 0
    )
    OR EXISTS (
        SELECT 1 FROM repeat_schedules AS s
        WHERE s.uniqueId = NEW.repeatScheduleId
          AND ((s.basedOnDate = 'Due' AND NEW.due IS NULL)
            OR (s.basedOnDate = 'Deferred' AND NEW.[deferred] IS NULL))
    )
)
BEGIN
    SELECT RAISE(ABORT, 'invalid project repeat schedule');
END;

CREATE TRIGGER project_repeat_schedule_update_guard
BEFORE UPDATE OF repeatScheduleId, [deferred], due ON projects
WHEN NEW.repeatScheduleId IS NOT NULL AND (
    EXISTS (SELECT 1 FROM tasks WHERE repeatScheduleId = NEW.repeatScheduleId)
    OR (NEW.repeatScheduleId IS NOT OLD.repeatScheduleId AND EXISTS (
        SELECT 1 FROM repeat_schedules AS s
        WHERE s.uniqueId = NEW.repeatScheduleId AND s.remainingCompletions = 0
    ))
    OR EXISTS (
        SELECT 1 FROM repeat_schedules AS s
        WHERE s.uniqueId = NEW.repeatScheduleId
          AND ((s.basedOnDate = 'Due' AND NEW.due IS NULL)
            OR (s.basedOnDate = 'Deferred' AND NEW.[deferred] IS NULL))
    )
)
BEGIN
    SELECT RAISE(ABORT, 'invalid project repeat schedule');
END;

CREATE TRIGGER repeat_schedule_based_on_guard
BEFORE UPDATE OF basedOnDate ON repeat_schedules
WHEN EXISTS (
    SELECT 1 FROM tasks
    WHERE repeatScheduleId = NEW.uniqueId
      AND ((NEW.basedOnDate = 'Due' AND due IS NULL)
        OR (NEW.basedOnDate = 'Deferred' AND [deferred] IS NULL))
) OR EXISTS (
    SELECT 1 FROM projects
    WHERE repeatScheduleId = NEW.uniqueId
      AND ((NEW.basedOnDate = 'Due' AND due IS NULL)
        OR (NEW.basedOnDate = 'Deferred' AND [deferred] IS NULL))
)
BEGIN
    SELECT RAISE(ABORT, 'repeat schedule owner lacks selected date');
END;

-- Count a transition from a non-Completed status into Completed.
-- Dropped does not consume a completion. A NULL balance means unlimited.
CREATE TRIGGER task_repeat_completion
AFTER UPDATE OF status ON tasks
WHEN NEW.status = 'Completed' AND OLD.status <> 'Completed'
 AND NEW.repeatScheduleId IS NOT NULL
BEGIN
    UPDATE repeat_schedules
    SET remainingCompletions = remainingCompletions - 1
    WHERE uniqueId = NEW.repeatScheduleId AND remainingCompletions > 0;
END;

CREATE TRIGGER project_repeat_completion
AFTER UPDATE OF status ON projects
WHEN NEW.status = 'Completed' AND OLD.status <> 'Completed'
 AND NEW.repeatScheduleId IS NOT NULL
BEGIN
    UPDATE repeat_schedules
    SET remainingCompletions = remainingCompletions - 1
    WHERE uniqueId = NEW.repeatScheduleId AND remainingCompletions > 0;
END;

-- A hard-deleted or detached occurrence releases its schedule only when no
-- other task or project still references it. Completed/Dropped rows remain.
CREATE TRIGGER task_repeat_schedule_cleanup_delete
AFTER DELETE ON tasks WHEN OLD.repeatScheduleId IS NOT NULL
BEGIN
    DELETE FROM repeat_schedules
    WHERE uniqueId = OLD.repeatScheduleId
      AND NOT EXISTS (SELECT 1 FROM tasks WHERE repeatScheduleId = OLD.repeatScheduleId)
      AND NOT EXISTS (SELECT 1 FROM projects WHERE repeatScheduleId = OLD.repeatScheduleId);
END;

CREATE TRIGGER task_repeat_schedule_cleanup_update
AFTER UPDATE OF repeatScheduleId ON tasks
WHEN OLD.repeatScheduleId IS NOT NULL
 AND OLD.repeatScheduleId IS NOT NEW.repeatScheduleId
BEGIN
    DELETE FROM repeat_schedules
    WHERE uniqueId = OLD.repeatScheduleId
      AND NOT EXISTS (SELECT 1 FROM tasks WHERE repeatScheduleId = OLD.repeatScheduleId)
      AND NOT EXISTS (SELECT 1 FROM projects WHERE repeatScheduleId = OLD.repeatScheduleId);
END;

CREATE TRIGGER project_repeat_schedule_cleanup_delete
AFTER DELETE ON projects WHEN OLD.repeatScheduleId IS NOT NULL
BEGIN
    DELETE FROM repeat_schedules
    WHERE uniqueId = OLD.repeatScheduleId
      AND NOT EXISTS (SELECT 1 FROM tasks WHERE repeatScheduleId = OLD.repeatScheduleId)
      AND NOT EXISTS (SELECT 1 FROM projects WHERE repeatScheduleId = OLD.repeatScheduleId);
END;

CREATE TRIGGER project_repeat_schedule_cleanup_update
AFTER UPDATE OF repeatScheduleId ON projects
WHEN OLD.repeatScheduleId IS NOT NULL
 AND OLD.repeatScheduleId IS NOT NEW.repeatScheduleId
BEGIN
    DELETE FROM repeat_schedules
    WHERE uniqueId = OLD.repeatScheduleId
      AND NOT EXISTS (SELECT 1 FROM tasks WHERE repeatScheduleId = OLD.repeatScheduleId)
      AND NOT EXISTS (SELECT 1 FROM projects WHERE repeatScheduleId = OLD.repeatScheduleId);
END;


-- Trigger: context_modified
CREATE TRIGGER context_modified
         AFTER UPDATE OF uniqueId,
                         name,
                         parentId,
                         status
            ON contexts
BEGIN
    UPDATE contexts
       SET modified = strftime('%Y-%m-%dT%H:%M:%SZ', 'now')
     WHERE uniqueId = NEW.uniqueId;
END;


-- Trigger: folder_modified
CREATE TRIGGER folder_modified
         AFTER UPDATE OF uniqueId,
                         name,
                         status
            ON folders
BEGIN
    UPDATE folders
       SET modified = strftime('%Y-%m-%dT%H:%M:%SZ', 'now')
     WHERE uniqueId = NEW.uniqueId;
END;


-- Trigger: project_modified
CREATE TRIGGER project_modified
         AFTER UPDATE OF uniqueId,
                         name,
                         contextId,
                         status,
                         created,
                         [deferred],
                         due,
                         repeatScheduleId,
                         completionApproach,
                         completeWithLast
            ON projects
BEGIN
    UPDATE projects
       SET modified = strftime('%Y-%m-%dT%H:%M:%SZ', 'now')
     WHERE uniqueId = NEW.uniqueId;
END;


-- Trigger: task_modified
CREATE TRIGGER task_modified
         AFTER UPDATE OF uniqueId,
                         name,
                         parentId,
                         contextId,
                         projectId,
                         status,
                         created,
                         [deferred],
                         due,
                         repeatScheduleId,
                         sortOrder,
                         completionApproach,
                         completeWithLast
            ON tasks
BEGIN
    UPDATE tasks
       SET modified = strftime('%Y-%m-%dT%H:%M:%SZ', 'now')
     WHERE uniqueId = NEW.uniqueId;
END;



-- Reserve project 1 as Inbox so every task has a real projectId.
INSERT INTO projects (uniqueId, uuid, name, completeWithLast)
SELECT 1, '00000000-0000-4000-8000-000000000001', 'Inbox', defaultCompleteWithLast FROM app_config WHERE uniqueId = 1;


