-- Parameters: :name, :completion_approach, :context_id (nullable),
-- :deferred (nullable), :due (nullable).
-- The global completeWithLast setting is copied at creation time.
INSERT INTO projects
    (name, completionApproach, contextId, [deferred], due, completeWithLast)
SELECT :name, :completion_approach, :context_id, :deferred, :due,
       defaultCompleteWithLast
FROM app_config
WHERE uniqueId = 1
RETURNING uniqueId;
