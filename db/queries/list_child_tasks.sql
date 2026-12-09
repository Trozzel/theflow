-- Parameter: :parent_id. Direct children only.
SELECT t.uniqueId, t.name, t.projectId, t.parentId,
       t.contextId, c.name AS contextName,
       t.sortOrder, t.status, t.flagged, t.[deferred], t.due,
       t.completionApproach, t.completeWithLast,
       t.repeatScheduleId
FROM tasks AS t
LEFT JOIN contexts AS c ON c.uniqueId = t.contextId
WHERE t.parentId = :parent_id
ORDER BY t.sortOrder, t.uniqueId;
