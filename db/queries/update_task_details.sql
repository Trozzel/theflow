-- Parameters: :task_id, :name, :notes (nullable), :context_id (nullable), :flagged (0 or 1),
-- :deferred (nullable), :due (nullable), :repeat_schedule_id (nullable),
-- :completion_approach, :complete_with_last (0 or 1).
-- A schema trigger retains the chosen Due or Deferred date for linked tasks.
UPDATE tasks
SET name = :name,
    notes = :notes,
    contextId = :context_id,
    flagged = :flagged,
    [deferred] = :deferred,
    due = :due,
    repeatScheduleId = :repeat_schedule_id,
    completionApproach = :completion_approach,
    completeWithLast = :complete_with_last,
    modified = strftime('%Y-%m-%dT%H:%M:%SZ', 'now')
WHERE uniqueId = :task_id
RETURNING uniqueId, name, contextId, flagged, [deferred], due,
          repeatScheduleId, completionApproach, completeWithLast, modified, notes;
