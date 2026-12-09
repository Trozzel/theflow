-- Parameters from plan_task_move.sql: :task_id, :source_project_id,
-- :source_parent_id (nullable), :source_sort_order, :target_project_id,
-- :target_parent_id (nullable), :target_sort_order.
-- Run after sibling positions have been adjusted in the same transaction.
UPDATE tasks
SET projectId = :target_project_id,
    parentId = :target_parent_id,
    sortOrder = :target_sort_order
WHERE uniqueId = :task_id
  AND projectId = :source_project_id
  AND parentId IS :source_parent_id
  AND sortOrder = :source_sort_order
RETURNING uniqueId, projectId, parentId, sortOrder;
