-- Parameter: :task_id
SELECT t.uuid,t.uniqueId, t.name, t.projectId, t.parentId, t.notes,
       t.contextId, c.name AS contextName,
       t.sortOrder, t.status, t.flagged,
       t.[deferred], t.due, t.created, t.modified,
       t.completionApproach, t.completeWithLast,
       t.repeatScheduleId,
       s.rruleSet, s.scheduleMode,
       s.basedOnDate, s.remainingCompletions
FROM tasks AS t
LEFT JOIN contexts AS c ON c.uniqueId = t.contextId
LEFT JOIN repeat_schedules AS s ON s.uniqueId = t.repeatScheduleId
WHERE t.uniqueId = :task_id;
