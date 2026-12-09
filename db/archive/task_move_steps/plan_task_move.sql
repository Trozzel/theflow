-- Parameters: :task_id, :target_project_id, :target_parent_id (nullable),
-- :target_sort_order. The target position is in the destination list after
-- removing the task from its old list. No row means the move is invalid.
WITH RECURSIVE subtree(uniqueId) AS (
    SELECT uniqueId FROM tasks WHERE uniqueId = :task_id
    UNION
    SELECT child.uniqueId
    FROM tasks AS child JOIN subtree AS parent ON child.parentId = parent.uniqueId
), candidate AS (
    SELECT t.uniqueId AS taskId,
           t.projectId AS sourceProjectId,
           t.parentId AS sourceParentId,
           t.sortOrder AS sourceSortOrder,
           :target_project_id AS targetProjectId,
           :target_parent_id AS targetParentId,
           :target_sort_order AS targetSortOrder,
           (t.projectId = :target_project_id
            AND t.parentId IS :target_parent_id) AS sameGroup
    FROM tasks AS t
    WHERE t.uniqueId = :task_id
)
SELECT c.*
FROM candidate AS c
WHERE EXISTS (
    SELECT 1 FROM projects WHERE uniqueId = c.targetProjectId
)
  AND (c.targetParentId IS NULL OR EXISTS (
      SELECT 1 FROM tasks AS parent
      WHERE parent.uniqueId = c.targetParentId
        AND parent.projectId = c.targetProjectId
  ))
  AND NOT EXISTS (
      SELECT 1 FROM subtree WHERE uniqueId = c.targetParentId
  )
  AND c.targetSortOrder BETWEEN 0 AND (
      SELECT COUNT(*) - c.sameGroup
      FROM tasks
      WHERE projectId = c.targetProjectId
        AND parentId IS c.targetParentId
  );
