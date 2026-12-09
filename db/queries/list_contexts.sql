-- Context picker, including OnHold and Dropped contexts for existing tasks.
SELECT uniqueId, name, parentId, status
FROM contexts
ORDER BY name COLLATE NOCASE, uniqueId;
