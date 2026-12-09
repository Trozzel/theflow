-- Parameter: :parent_folder_id (nullable). NULL lists root items.
-- Folders and projects share one ordered sibling list; Inbox is absent.
SELECT si.uniqueId AS sidebarItemId, si.parentFolderId, si.sortOrder,
       si.folderId, si.projectId,
       CASE WHEN si.folderId IS NOT NULL THEN 'Folder' ELSE 'Project' END AS itemType,
       COALESCE(f.name, p.name) AS name,
       COALESCE(f.status, p.status) AS status
FROM sidebar_items AS si
LEFT JOIN folders AS f ON f.uniqueId = si.folderId
LEFT JOIN projects AS p ON p.uniqueId = si.projectId
WHERE si.parentFolderId IS :parent_folder_id
ORDER BY si.sortOrder, si.uniqueId;
