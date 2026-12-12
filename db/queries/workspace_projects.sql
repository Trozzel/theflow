-- Active folders and projects in depth-first sidebar order.
WITH RECURSIVE entries AS (
    SELECT s.uniqueId, s.parentFolderId, s.folderId, s.projectId, s.sortOrder,
           coalesce(f.name, p.name) AS name, p.completionApproach, p.completeWithLast, p.due, p.[deferred],p.repeatScheduleId, p.notes,
           printf('%020d.%020d', s.sortOrder, s.uniqueId) AS orderKey
    FROM sidebar_items s
    LEFT JOIN folders f ON f.uniqueId = s.folderId
    LEFT JOIN projects p ON p.uniqueId = s.projectId
    WHERE coalesce(f.status, p.status) = 'Active'
), tree AS (
    SELECT e.*, e.name AS path, e.orderKey AS treeOrder
    FROM entries e WHERE e.parentFolderId IS NULL
    UNION ALL
    SELECT e.*, t.path || ' / ' || e.name, t.treeOrder || '/' || e.orderKey
    FROM tree t JOIN entries e ON e.parentFolderId = t.folderId
)
SELECT uniqueId, parentFolderId, folderId, projectId, sortOrder, name, path,
       completionApproach, completeWithLast, due, [deferred], repeatScheduleId, notes
FROM tree ORDER BY treeOrder;
