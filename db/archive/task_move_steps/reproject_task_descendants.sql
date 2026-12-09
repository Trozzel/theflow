-- Parameters: :task_id, :target_project_id.
-- Use after placing the moved task when its project changed. Descendants
-- retain their parentId and sortOrder; every task stores its projectId.
WITH RECURSIVE descendants(uniqueId) AS (
    SELECT uniqueId FROM tasks WHERE parentId = :task_id
    UNION
    SELECT child.uniqueId
    FROM tasks AS child
    JOIN descendants AS parent ON child.parentId = parent.uniqueId
)
UPDATE tasks
SET projectId = :target_project_id
WHERE uniqueId IN (SELECT uniqueId FROM descendants);
