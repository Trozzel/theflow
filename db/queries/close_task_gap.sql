-- Parameters: :project_id, :parent_id (nullable), :deleted_sort_order.
-- Use the values returned by delete_leaf_task.sql in the same transaction.
UPDATE tasks
SET sortOrder = sortOrder - 1
WHERE projectId = :project_id
  AND parentId IS :parent_id
  AND sortOrder > :deleted_sort_order;
