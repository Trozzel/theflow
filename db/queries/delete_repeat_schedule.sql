-- Parameter: :schedule_id. Stop the entire series. ON DELETE SET NULL
-- detaches all existing task/project occurrences; their history stays.
DELETE FROM repeat_schedules
WHERE uniqueId = :schedule_id
RETURNING uniqueId;
