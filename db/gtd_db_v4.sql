--
-- TheFlow schema draft based on gtd_db_v3.sql.
-- Load into a new empty database; this is not a migration for existing v3 data.
-- Project 1 is the built-in Inbox. Task sortOrder is scoped to its immediate
-- parent task, or to its project when parentId is NULL.
-- Sidebar items (folders and projects) share one order per parent folder.
-- Inbox has no sidebar item. Projects cannot contain other projects.
-- A repeat schedule belongs to exactly one task or project occurrence.
--
-- Text encoding used: UTF-8
--
PRAGMA foreign_keys = OFF;
BEGIN TRANSACTION;

-- The application reads this default when creating a project or task. Each
-- created row stores its own completeWithLast value, so changing the default
-- does not change existing rows.
CREATE TABLE app_config (
    uniqueId                INTEGER PRIMARY KEY CHECK (uniqueId = 1),
    defaultCompleteWithLast INTEGER NOT NULL DEFAULT 0
                                    CHECK (defaultCompleteWithLast IN (0, 1))
);
INSERT INTO app_config (uniqueId) VALUES (1);

-- Table: contexts
CREATE TABLE contexts (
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
    created  TEXT    DEFAULT (datetime('now', 'utc') ) 
                     NOT NULL
                     CHECK (created = datetime(created) ),
    modified TEXT    DEFAULT (datetime('now', 'utc') ) 
                     NOT NULL
                     CHECK (modified = datetime(modified) ) 
);


-- Table: folders
CREATE TABLE folders (
    uniqueId INTEGER PRIMARY KEY ASC AUTOINCREMENT
                     UNIQUE
                     NOT NULL,
    name     TEXT    NOT NULL,
    status   TEXT    NOT NULL
                     DEFAULT Active
                     CONSTRAINT foldersStatus CHECK (status = "Active" OR 
                                                     status = "Dropped"),
    created  TEXT    DEFAULT (datetime('now', 'utc') ) 
                     NOT NULL
                     CHECK (created = datetime(created) ),
    modified TEXT    DEFAULT (datetime('now', 'utc') ) 
                     NOT NULL
                     CHECK (modified = datetime(modified) ) 
);


-- Table: projects
CREATE TABLE projects (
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
    created          TEXT      DEFAULT (datetime('now', 'utc') ) 
                               NOT NULL
                               CHECK (created = datetime(created) ),
    modified         TEXT      DEFAULT (datetime('now', 'utc') ) 
                               NOT NULL
                               CHECK (modified = datetime(modified) ),
    contextId        INTEGER   DEFAULT NULL
                               REFERENCES contexts (uniqueId) ON UPDATE CASCADE
                                                              ON DELETE SET DEFAULT,
    flagged          INTEGER   NOT NULL
                               DEFAULT false
                               CHECK (flagged = 0 OR 
                                      flagged = 1),
    [deferred]       TEXT      CHECK ("deferred" = datetime("deferred") ),
    due              TEXT      CHECK (due = datetime(due) ),
    completionApproach TEXT    NOT NULL DEFAULT 'Parallel'
                               CHECK (completionApproach IN ('Parallel', 'Sequential')),
    completeWithLast INTEGER   NOT NULL
                               CHECK (completeWithLast = 0 OR 
                                      completeWithLast = 1) 
);

-- Reserve project 1 as Inbox so every task has a real projectId.
INSERT INTO projects (uniqueId, name, completeWithLast)
SELECT 1, 'Inbox', defaultCompleteWithLast FROM app_config WHERE uniqueId = 1;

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
    created        TEXT      DEFAULT (datetime('now', 'utc') ) 
                             NOT NULL
                             CHECK (created = datetime(created) ),
    modified       TEXT      DEFAULT (datetime('now', 'utc') ) 
                             NOT NULL
                             CHECK (modified = datetime(modified) ),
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
    [deferred]     TEXT      CHECK (tasks.[deferred] = datetime(tasks.[deferred]) ),
    due            TEXT      CHECK (tasks.due = datetime(tasks.due) ),
    completionApproach TEXT NOT NULL DEFAULT 'Parallel'
                            CHECK (completionApproach IN ('Parallel', 'Sequential')),
    completeWithLast INTEGER NOT NULL
                             CHECK (completeWithLast IN (0, 1))
);

-- This supports ordered sibling reads and sequential availability queries.
-- Reordering and moving tasks must maintain 0..n-1 within each sibling group.
CREATE INDEX tasks_sibling_order
ON tasks (projectId, parentId, sortOrder, uniqueId);

-- One schedule per occurrence. Completing a repeating item copies its rule
-- into a new schedule owned by the next task or project. Hard-deleting an
-- occurrence deletes only its own schedule.
--
-- dtstart is a complete RFC 5545 DTSTART property, including TZID when
-- applicable. rrule is the value after "RRULE:"; for example,
-- FREQ=WEEKLY;BYDAY=TU,WE. Rust validates and evaluates both fields.
-- RFC COUNT is deliberately excluded: remainingCompletions counts actual
-- completions or drops, while skipped calendar dates do not consume it.
-- An RFC UNTIL inside rrule represents End On Date; no UNTIL and a NULL
-- remainingCompletions value represent Never.
CREATE TABLE repeat_schedules (
    uniqueId              INTEGER PRIMARY KEY,
    taskId                INTEGER UNIQUE
                          REFERENCES tasks (uniqueId) ON DELETE CASCADE,
    projectId             INTEGER UNIQUE
                          REFERENCES projects (uniqueId) ON DELETE CASCADE,
    dtstart               TEXT NOT NULL CHECK (length(trim(dtstart)) > 0),
    rrule                 TEXT NOT NULL CHECK (length(trim(rrule)) > 0),
    scheduleMode          TEXT NOT NULL
                          CHECK (scheduleMode IN ('Regularly', 'FromCompletion')),
    basedOnDate           TEXT NOT NULL
                          CHECK (basedOnDate IN ('Due', 'Deferred')),
    remainingCompletions  INTEGER CHECK (remainingCompletions > 0),
    CHECK ((taskId IS NOT NULL) <> (projectId IS NOT NULL)),
    CHECK (instr(upper(rrule), 'COUNT=') = 0),
    CHECK (remainingCompletions IS NULL OR instr(upper(rrule), 'UNTIL=') = 0)
);


-- Trigger: context_modified
CREATE TRIGGER context_modified
         AFTER UPDATE OF uniqueId,
                         name,
                         parentId,
                         status
            ON contexts
BEGIN
    UPDATE contexts
       SET modified = datetime('now', 'utc') 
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
       SET modified = datetime('now', 'utc') 
     WHERE uniqueId = NEW.uniqueId;
END;


-- Trigger: project_modified
CREATE TRIGGER project_modified
         AFTER UPDATE OF uniqueId,
                         name,
                         contextId,
                         status,
                         created,
                         due,
                         completionApproach,
                         completeWithLast
            ON projects
BEGIN
    UPDATE projects
       SET modified = datetime('now', 'utc') 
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
                         due,
                         sortOrder,
                         completionApproach,
                         completeWithLast
            ON tasks
BEGIN
    UPDATE tasks
       SET modified = datetime('now', 'utc') 
     WHERE uniqueId = NEW.uniqueId;
END;


COMMIT TRANSACTION;
PRAGMA foreign_keys = ON;
