-- Parameter: :project_id
SELECT p.uniqueId, p.name, p.status,
       p.contextId, c.name AS contextName,
       si.parentFolderId, si.sortOrder AS sidebarSortOrder,
       p.flagged, p.[deferred], p.due,
       p.completionApproach, p.completeWithLast,
       p.repeatScheduleId,
       s.rruleSet, s.scheduleMode,
       s.basedOnDate, s.remainingCompletions, p.notes
FROM projects AS p
LEFT JOIN contexts AS c ON c.uniqueId = p.contextId
LEFT JOIN sidebar_items AS si ON si.projectId = p.uniqueId
LEFT JOIN repeat_schedules AS s ON s.uniqueId = p.repeatScheduleId
WHERE p.uniqueId = :project_id;
