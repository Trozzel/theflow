-- Children of the hidden legacy context appear at the root of the picker.
SELECT c.uniqueId, c.name, parent.uniqueId AS parentId, c.status
FROM visible_contexts AS c
LEFT JOIN visible_contexts AS parent ON parent.uniqueId = c.parentId
ORDER BY c.name COLLATE NOCASE, c.uniqueId;
