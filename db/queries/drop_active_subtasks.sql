WITH RECURSIVE descendants(id) AS (
    SELECT uniqueId FROM tasks WHERE parentId = :task_id
    UNION ALL
    SELECT t.uniqueId FROM tasks t JOIN descendants d ON t.parentId = d.id
)
UPDATE tasks SET status = 'Dropped'
WHERE status = 'Active' AND uniqueId IN (SELECT id FROM descendants);
