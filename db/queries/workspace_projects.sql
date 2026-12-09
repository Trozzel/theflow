-- Flatten the sidebar in display order. Keep folder paths in project labels.
WITH RECURSIVE items(folderId, projectId, label, position) AS (
    SELECT s.folderId, s.projectId, coalesce(f.name, p.name), printf('%020d', s.sortOrder)
    FROM sidebar_items s
    LEFT JOIN folders f ON f.uniqueId = s.folderId
    LEFT JOIN projects p ON p.uniqueId = s.projectId
    WHERE s.parentFolderId IS NULL AND coalesce(f.status, p.status) = 'Active'
    UNION ALL
    SELECT s.folderId, s.projectId, parent.label || ' / ' || coalesce(f.name, p.name),
           parent.position || '/' || printf('%020d', s.sortOrder)
    FROM items parent JOIN sidebar_items s ON s.parentFolderId = parent.folderId
    LEFT JOIN folders f ON f.uniqueId = s.folderId
    LEFT JOIN projects p ON p.uniqueId = s.projectId
    WHERE coalesce(f.status, p.status) = 'Active'
)
SELECT projectId, label FROM items WHERE projectId IS NOT NULL ORDER BY position;
