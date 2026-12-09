-- Parameter: :task_id. Run with close_task_gap.sql in one transaction.
-- Tasks with children are intentionally rejected. A trigger removes the
-- linked repeat schedule only when no other occurrence references it.
DELETE FROM tasks
WHERE uniqueId = :task_id
  AND NOT EXISTS (
      SELECT 1 FROM tasks AS child
      WHERE child.parentId = :task_id
  )
RETURNING uniqueId, projectId, parentId, sortOrder;
