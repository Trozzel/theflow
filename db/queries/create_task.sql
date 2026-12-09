-- Parameters: :name, :project_id, :parent_id (nullable),
-- :context_id (required), :sort_order, :flagged, :deferred (nullable),
-- :due (nullable), :repeat_schedule_id (nullable), :completion_approach,
-- :complete_with_last.
-- The requested position must be in the sibling range and unoccupied.
-- For a middle insertion, run shift_tasks_for_insert.sql first, in the same
-- transaction. A parent task must belong to the requested project.
INSERT INTO tasks
    (name, projectId, parentId, contextId, sortOrder, flagged,
     [deferred], due, repeatScheduleId, completionApproach, completeWithLast)
SELECT :name, :project_id, :parent_id, :context_id, :sort_order, :flagged,
       :deferred, :due, :repeat_schedule_id, :completion_approach,
       :complete_with_last
FROM app_config AS c
WHERE c.uniqueId = 1
  AND :context_id IS NOT NULL
  AND :sort_order BETWEEN 0 AND (
      SELECT COUNT(*) FROM tasks
      WHERE projectId = :project_id AND parentId IS :parent_id
  )
  AND NOT EXISTS (
      SELECT 1 FROM tasks
      WHERE projectId = :project_id AND parentId IS :parent_id
        AND sortOrder = :sort_order
  )
  AND (:parent_id IS NULL OR EXISTS (
      SELECT 1 FROM tasks AS parent
      WHERE parent.uniqueId = :parent_id
        AND parent.projectId = :project_id
  ))
RETURNING uniqueId, sortOrder;
