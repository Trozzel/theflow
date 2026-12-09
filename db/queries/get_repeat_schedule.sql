-- Parameter: :schedule_id. Returns no row if the schedule does not exist.
SELECT uniqueId, rruleSet, scheduleMode, basedOnDate,
       remainingCompletions
FROM repeat_schedules
WHERE uniqueId = :schedule_id;
