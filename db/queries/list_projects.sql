-- Project directory, not the mixed folder/project sidebar. Includes Inbox.
SELECT p.uniqueId, p.name, p.status,
       p.contextId, c.name AS contextName,
       si.parentFolderId, si.sortOrder AS sidebarSortOrder,
       p.flagged, p.[deferred], p.due,
       p.completionApproach, p.completeWithLast,
       p.repeatScheduleId, p.notes
FROM projects AS p
LEFT JOIN contexts AS c ON c.uniqueId = p.contextId
LEFT JOIN sidebar_items AS si ON si.projectId = p.uniqueId
ORDER BY p.name COLLATE NOCASE, p.uniqueId;
