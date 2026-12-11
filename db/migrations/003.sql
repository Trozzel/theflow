CREATE TABLE task_tags (
    uniqueId INTEGER PRIMARY KEY,
    uuid TEXT NOT NULL UNIQUE DEFAULT (
      lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' ||
      substr(lower(hex(randomblob(2))),2) || '-8' || substr(lower(hex(randomblob(2))),2) ||
      '-' || lower(hex(randomblob(6)))
    ),
    taskId INTEGER NOT NULL REFERENCES tasks(uniqueId) ON DELETE CASCADE,
    contextId INTEGER NOT NULL REFERENCES contexts(uniqueId) ON DELETE RESTRICT,
    UNIQUE(taskId, contextId)
);
-- Include assignments from earlier versions and their portable journal entries.
CREATE VIEW task_contexts AS
SELECT uniqueId AS taskId, contextId FROM tasks WHERE contextId IS NOT NULL
UNION SELECT taskId, contextId FROM task_tags;
