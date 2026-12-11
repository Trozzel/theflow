-- The original Inbox context has a stable UUID used by earlier journal entries.
-- Keep that identity available for replay. Show it as a tag only if customized.
CREATE VIEW visible_contexts AS
SELECT c.* FROM contexts AS c
WHERE c.uuid <> '00000000-0000-4000-8000-000000000002'
   OR c.name <> 'Inbox' OR c.parentId IS NOT NULL
   OR EXISTS (SELECT 1 FROM contexts AS child WHERE child.parentId = c.uniqueId)
   OR EXISTS (SELECT 1 FROM task_tags AS link WHERE link.contextId = c.uniqueId)
   OR EXISTS (SELECT 1 FROM projects AS p WHERE p.contextId = c.uniqueId);
