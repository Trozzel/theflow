-- Parameters: :task_id, :target_project_id, :target_parent_id (nullable),
-- :target_sort_order. The target position is measured after removing the task
-- from its current sibling list. One UPDATE atomically changes the moved task,
-- affected siblings, and descendants when the project changes.
-- No returned row means an invalid move. A valid move returns every changed
-- row, with movedTask = 1 on the moved task. Consume all RETURNING rows.
-- MATERIALIZED freezes the plan and old row values before the UPDATE.
WITH RECURSIVE subtree(uniqueId) AS (
    SELECT uniqueId FROM tasks WHERE uniqueId = :task_id
    UNION
    SELECT child.uniqueId
    FROM tasks AS child JOIN subtree AS parent ON child.parentId = parent.uniqueId
), plan AS MATERIALIZED (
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
      AND EXISTS (SELECT 1 FROM projects WHERE uniqueId = :target_project_id)
      AND (:target_parent_id IS NULL OR EXISTS (
          SELECT 1 FROM tasks AS parent
          WHERE parent.uniqueId = :target_parent_id
            AND parent.projectId = :target_project_id
      ))
      AND NOT EXISTS (
          SELECT 1 FROM subtree WHERE uniqueId = :target_parent_id
      )
      AND :target_sort_order BETWEEN 0 AND (
          SELECT COUNT(*) - (t.projectId = :target_project_id
                             AND t.parentId IS :target_parent_id)
          FROM tasks
          WHERE projectId = :target_project_id
            AND parentId IS :target_parent_id
      )
), changes(uniqueId, newProjectId, newParentId, newSortOrder) AS MATERIALIZED (
    -- The moved task.
    SELECT taskId, targetProjectId, targetParentId, targetSortOrder FROM plan
    UNION ALL
    -- Shift siblings between positions when staying in the same list.
    SELECT t.uniqueId, t.projectId, t.parentId,
           CASE WHEN p.sourceSortOrder < p.targetSortOrder
                THEN t.sortOrder - 1 ELSE t.sortOrder + 1 END
    FROM tasks AS t CROSS JOIN plan AS p
    WHERE p.sameGroup
      AND t.projectId = p.sourceProjectId
      AND t.parentId IS p.sourceParentId
      AND t.uniqueId <> p.taskId
      AND ((p.sourceSortOrder < p.targetSortOrder
            AND t.sortOrder > p.sourceSortOrder
            AND t.sortOrder <= p.targetSortOrder)
        OR (p.sourceSortOrder > p.targetSortOrder
            AND t.sortOrder >= p.targetSortOrder
            AND t.sortOrder < p.sourceSortOrder))
    UNION ALL
    -- Close the gap when leaving a list.
    SELECT t.uniqueId, t.projectId, t.parentId, t.sortOrder - 1
    FROM tasks AS t CROSS JOIN plan AS p
    WHERE NOT p.sameGroup
      AND t.projectId = p.sourceProjectId
      AND t.parentId IS p.sourceParentId
      AND t.sortOrder > p.sourceSortOrder
    UNION ALL
    -- Open a gap when entering a different list.
    SELECT t.uniqueId, t.projectId, t.parentId, t.sortOrder + 1
    FROM tasks AS t CROSS JOIN plan AS p
    WHERE NOT p.sameGroup
      AND t.projectId = p.targetProjectId
      AND t.parentId IS p.targetParentId
      AND t.sortOrder >= p.targetSortOrder
    UNION ALL
    -- Every descendant stores its project ID, but retains its local position.
    SELECT t.uniqueId, p.targetProjectId, t.parentId, t.sortOrder
    FROM tasks AS t
    JOIN subtree AS s ON s.uniqueId = t.uniqueId
    CROSS JOIN plan AS p
    WHERE p.sourceProjectId <> p.targetProjectId
      AND t.uniqueId <> p.taskId
)
UPDATE tasks
SET (projectId, parentId, sortOrder) = (
    SELECT newProjectId, newParentId, newSortOrder
    FROM changes WHERE changes.uniqueId = tasks.uniqueId
)
WHERE uniqueId IN (SELECT uniqueId FROM changes)
RETURNING uniqueId, projectId, parentId, sortOrder,
          (uniqueId = :task_id) AS movedTask;
