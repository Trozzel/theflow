-- Parameters: :project_id, :schedule_id. Attach an occurrence to its series.
-- A trigger checks the selected Due/Deferred date and rejects a schedule
-- already used by tasks. A zero completion balance cannot be attached.
UPDATE projects
SET repeatScheduleId = :schedule_id
WHERE uniqueId = :project_id
  AND EXISTS (
      SELECT 1 FROM repeat_schedules AS s
      WHERE s.uniqueId = :schedule_id
        AND (s.remainingCompletions IS NULL OR s.remainingCompletions > 0)
  )
RETURNING uniqueId, repeatScheduleId;
