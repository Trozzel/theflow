-- Parameters from plan_task_move.sql: :task_id, :source_project_id,
-- :source_parent_id (nullable), :source_sort_order, :target_sort_order.
-- Use only when source and destination are the same sibling group.
UPDATE tasks
SET sortOrder = CASE
    WHEN :source_sort_order < :target_sort_order THEN sortOrder - 1
    ELSE sortOrder + 1
END
WHERE projectId = :source_project_id
  AND parentId IS :source_parent_id
  AND uniqueId <> :task_id
  AND (
      (:source_sort_order < :target_sort_order
       AND sortOrder > :source_sort_order
       AND sortOrder <= :target_sort_order)
      OR
      (:source_sort_order > :target_sort_order
       AND sortOrder >= :target_sort_order
       AND sortOrder < :source_sort_order)
  );
