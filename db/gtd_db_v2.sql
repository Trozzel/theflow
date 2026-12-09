--
-- TheFlow schema draft based on gtd_db.sql.
-- Project 1 is the built-in Inbox. Task sortOrder is scoped to its immediate
-- parent task, or to its project when parentId is NULL.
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
    parentId INTEGER DEFAULT NULL
                     REFERENCES folders (uniqueId) ON UPDATE CASCADE
                                                   ON DELETE SET DEFAULT,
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
    parentId         INTEGER   DEFAULT NULL
                               REFERENCES projects (uniqueId) ON UPDATE CASCADE
                                                              ON DELETE SET DEFAULT,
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
    folderId         INTEGER   DEFAULT NULL
                               REFERENCES folders (uniqueId) ON UPDATE CASCADE
                                                             ON DELETE SET DEFAULT,
    flagged          INTEGER   NOT NULL
                               DEFAULT false
                               CHECK (flagged = 0 OR 
                                      flagged = 1),
    [deferred]       TEXT      CHECK ("deferred" = datetime("deferred") ),
    due              TEXT      CHECK (due = datetime(due) ),
    isRepeating      INTEGER   NOT NULL
                               DEFAULT false
                               CHECK (isRepeating = 0 OR 
                                      isRepeating = 1),
    repeatFrom       TEXT      NOT NULL
                               DEFAULT Due
                               CHECK (repeatFrom = "Due" OR 
                                      "Deferred"),
    repeatSchedule   CHAR (50) DEFAULT ('30 16 * * *') 
                               NOT NULL,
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
    isRepeating    INT       NOT NULL
                             DEFAULT false
                             CHECK (isRepeating = 0 OR 
                                    isRepeating = 1),
    repeatFrom     TEXT      NOT NULL
                             DEFAULT Due
                             CHECK (repeatFrom = 'Due' OR 
                                    repeatFrom = 'Deferred'),
    repeatSchedule CHAR (50) NOT NULL
                             DEFAULT ('30 16 * * *'),
    completionApproach TEXT NOT NULL DEFAULT 'Parallel'
                            CHECK (completionApproach IN ('Parallel', 'Sequential')),
    completeWithLast INTEGER NOT NULL
                             CHECK (completeWithLast IN (0, 1))
);

-- This supports ordered sibling reads and sequential availability queries.
-- Reordering and moving tasks must maintain 0..n-1 within each sibling group.
CREATE INDEX tasks_sibling_order
ON tasks (projectId, parentId, sortOrder, uniqueId);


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
     WHERE name = NEW.name;
END;


-- Trigger: folder_modified
CREATE TRIGGER folder_modified
         AFTER UPDATE OF uniqueId,
                         name,
                         parentId,
                         status
            ON folders
BEGIN
    UPDATE folders
       SET modified = datetime('now', 'utc') 
     WHERE name = NEW.name;
END;


-- Trigger: project_modified
CREATE TRIGGER project_modified
         AFTER UPDATE OF uniqueId,
                         name,
                         parentId,
                         contextId,
                         folderId,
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
                         isRepeating,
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
