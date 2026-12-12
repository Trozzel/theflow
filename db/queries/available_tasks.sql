-- List available leaves or the task outline, including reasons a task is unavailable.
WITH RECURSIVE
scoped AS (
    SELECT * FROM tasks WHERE :project_id IS NULL OR projectId = :project_id
),
siblings AS (
    SELECT uniqueId, first_value(uniqueId) OVER (
        PARTITION BY projectId, parentId ORDER BY sortOrder, uniqueId
    ) AS firstId
    FROM scoped WHERE status = 'Active'
),
outline(id, reason, blocker, deferredUntil) AS (
    SELECT t.uniqueId,
        CASE
            WHEN t.status <> 'Active' OR p.status <> 'Active' THEN 'inactive'
            WHEN p.uniqueId <> 1 AND p.completionApproach = 'Sequential' AND s.firstId <> t.uniqueId THEN 'sequence'
            WHEN julianday(p.[deferred]) > julianday(:at)
              OR julianday(t.[deferred]) > julianday(:at) THEN 'deferred'
        END,
        CASE
            WHEN p.uniqueId <> 1 AND p.completionApproach = 'Sequential' AND s.firstId <> t.uniqueId THEN s.firstId
            WHEN julianday(t.[deferred]) > julianday(:at) THEN t.uniqueId
        END,
        CASE
            WHEN julianday(p.[deferred]) > COALESCE(julianday(t.[deferred]), 0)
                THEN p.[deferred]
            ELSE t.[deferred]
        END
    FROM scoped t JOIN projects p ON p.uniqueId = t.projectId
    LEFT JOIN siblings s ON s.uniqueId = t.uniqueId
    WHERE t.parentId IS NULL
    UNION ALL
    SELECT t.uniqueId,
        CASE
            WHEN t.status <> 'Active' THEN 'inactive'
            WHEN o.reason IS NOT NULL THEN o.reason
            WHEN p.completionApproach = 'Sequential' AND s.firstId <> t.uniqueId THEN 'sequence'
            WHEN julianday(t.[deferred]) > julianday(:at) THEN 'deferred'
        END,
        CASE
            WHEN o.reason = 'inactive' AND o.blocker IS NULL THEN p.uniqueId
            WHEN o.reason IS NOT NULL THEN o.blocker
            WHEN p.completionApproach = 'Sequential' AND s.firstId <> t.uniqueId THEN s.firstId
            WHEN julianday(t.[deferred]) > julianday(:at) THEN t.uniqueId
        END,
        CASE
            WHEN julianday(o.deferredUntil) > COALESCE(julianday(t.[deferred]), 0)
                THEN o.deferredUntil
            ELSE t.[deferred]
        END
    FROM outline o JOIN scoped p ON p.uniqueId = o.id
    JOIN scoped t ON t.parentId = p.uniqueId AND t.projectId = p.projectId
    LEFT JOIN siblings s ON s.uniqueId = t.uniqueId
),
visible(id, parentId) AS (
    SELECT uniqueId, parentId FROM scoped WHERE status = 'Active'
    UNION
    SELECT t.uniqueId, t.parentId FROM scoped t JOIN visible v ON t.uniqueId = v.parentId
),
rows AS (
    SELECT t.*, o.reason, o.deferredUntil, blocker.name AS blockerName,
           EXISTS(SELECT 1 FROM scoped c WHERE c.parentId = t.uniqueId AND c.status = 'Active') AS hasActiveChildren
    FROM scoped t JOIN outline o ON o.id = t.uniqueId
    JOIN visible v ON v.id = t.uniqueId
    LEFT JOIN scoped blocker ON blocker.uniqueId = o.blocker AND o.blocker <> t.uniqueId
)
SELECT rows.*, p.name AS projectName FROM rows
JOIN projects AS p ON p.uniqueId = rows.projectId
WHERE (NOT :available_only OR (reason IS NULL AND NOT hasActiveChildren))
  AND (:search IS NULL OR (rows.status = 'Active' AND instr(lower(rows.name), lower(:search)) > 0))
  AND (COALESCE(:flagged_only, 0) = 0 OR (rows.status = 'Active' AND rows.flagged))
ORDER BY rows.projectId, rows.parentId, rows.sortOrder, rows.uniqueId;
