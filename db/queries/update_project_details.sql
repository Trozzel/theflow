-- Parameters: :project_id, :name, :notes (nullable), :context_id (nullable),
-- :flagged (0 or 1), :deferred (nullable), :due (nullable),
-- :completion_approach, :complete_with_last (0 or 1).
-- Sidebar parent/position and project status are separate operations.
UPDATE projects
SET name = :name,
    notes = :notes,
    contextId = :context_id,
    flagged = :flagged,
    [deferred] = :deferred,
    due = :due,
    completionApproach = :completion_approach,
    completeWithLast = :complete_with_last,
    modified = strftime('%Y-%m-%dT%H:%M:%SZ','now')
WHERE uniqueId = :project_id
RETURNING uniqueId, name, contextId, flagged, [deferred], due,
          completionApproach, completeWithLast, modified, notes;
