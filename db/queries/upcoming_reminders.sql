-- Times are Unix seconds. Use only explicit dates, so deferring a project
-- does not generate a separate notification for every child.
WITH RECURSIVE active_tasks AS (
    SELECT t.uniqueId, t.uuid, t.name, t.due, t.[deferred]
    FROM tasks t JOIN projects p ON p.uniqueId = t.projectId
    WHERE t.parentId IS NULL AND t.status = 'Active' AND p.status = 'Active'
    UNION ALL
    SELECT t.uniqueId, t.uuid, t.name, t.due, t.[deferred]
    FROM tasks t JOIN active_tasks parent ON parent.uniqueId = t.parentId
    WHERE t.status = 'Active'
), items AS (
    SELECT 'task.' || uuid AS id, name, due, [deferred] FROM active_tasks
    UNION ALL
    SELECT 'project.' || uuid, name, due, [deferred] FROM projects
    WHERE uniqueId <> 1 AND status = 'Active'
), alerts AS (
    SELECT id || '.due' AS id, name, 'Due now' AS label, unixepoch(due) AS fire
    FROM items WHERE :due
    UNION ALL
    SELECT id || '.early', name, CASE :minutes
               WHEN 60 THEN 'Due in 1 hour'
               WHEN 120 THEN 'Due in 2 hours'
               WHEN 1440 THEN 'Due in 1 day'
               ELSE 'Due in ' || :minutes || ' minutes'
           END,
           unixepoch(due) - :minutes * 60 FROM items WHERE :minutes > 0
    UNION ALL
    SELECT id || '.deferred', name, 'Defer date reached', unixepoch([deferred])
    FROM items WHERE :deferred
)
SELECT id, name, label, fire FROM alerts WHERE fire > :now
ORDER BY fire, id LIMIT 60;
