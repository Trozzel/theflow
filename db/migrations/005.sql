-- Old tag edits could copy the automatic Inbox context into task_tags.
-- Both representations refer to the same reserved context used in sync history.
DROP VIEW visible_contexts;
CREATE VIEW visible_contexts AS
SELECT * FROM contexts
WHERE uuid <> '00000000-0000-4000-8000-000000000002'
   OR name <> 'Inbox' OR parentId IS NOT NULL;
