-- Parameters: :project_id, :parent_id (nullable), :sort_order.
-- Run with create_task.sql in one transaction. No-op for an append.
UPDATE tasks
SET sortOrder = sortOrder + 1
WHERE projectId = :project_id
  AND parentId IS :parent_id
  AND sortOrder >= :sort_order;
