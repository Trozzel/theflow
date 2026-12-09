CREATE TABLE watch_receipts (
    actionId TEXT PRIMARY KEY,
    payload TEXT NOT NULL
);

CREATE TABLE journal (
    seq INTEGER PRIMARY KEY, id TEXT UNIQUE NOT NULL, body TEXT NOT NULL,
    inverse TEXT NOT NULL, sent INTEGER NOT NULL DEFAULT 0, undone INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE entity_versions (id TEXT PRIMARY KEY, revision INTEGER NOT NULL);
CREATE TABLE sync_state (id INTEGER PRIMARY KEY CHECK(id=1), cursor INTEGER NOT NULL);
INSERT INTO sync_state VALUES(1,0);

ALTER TABLE tasks ADD COLUMN previousOccurrence TEXT;
CREATE UNIQUE INDEX tasks_one_successor ON tasks(previousOccurrence);
ALTER TABLE projects ADD COLUMN previousOccurrence TEXT;
CREATE UNIQUE INDEX projects_one_successor ON projects(previousOccurrence);

-- Offline captures on different devices share the same built-in context.
INSERT INTO contexts(uuid,name) VALUES ('00000000-0000-4000-8000-000000000002','Inbox');
