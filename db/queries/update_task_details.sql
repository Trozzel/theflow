-- Parameters: :task_id, :name, :context_id (required), :flagged (0 or 1),
-- :deferred (nullable), :due (nullable), :repeat_schedule_id (nullable),
-- :completion_approach, :complete_with_last (0 or 1).
-- A schema trigger retains the chosen Due or Deferred date for linked tasks.
UPDATE tasks
SET name = :name,
    contextId = :context_id,
    flagged = :flagged,
    [deferred] = :deferred,
    due = :due,
    repeatScheduleId = :repeat_schedule_id,
    completionApproach = :completion_approach,
    completeWithLast = :complete_with_last,
    modified = strftime('%Y-%m-%dT%H:%M:%SZ', 'now')
WHERE uniqueId = :task_id
  AND :context_id IS NOT NULL
RETURNING uniqueId, name, contextId, flagged, [deferred], due,
          repeatScheduleId, completionApproach, completeWithLast, modified;
