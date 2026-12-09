-- An active branch is reachable only when its container allows it.
WITH RECURSIVE reachable(id) AS (
 SELECT t.uniqueId FROM tasks t JOIN projects p ON p.uniqueId=t.projectId
 WHERE t.parentId IS NULL AND t.status='Active' AND p.status='Active'
 AND (p.[deferred] IS NULL OR julianday(p.[deferred])<=julianday(:at))
 AND (p.completionApproach='Parallel' OR NOT EXISTS
 (SELECT 1 FROM tasks s WHERE s.parentId IS NULL AND s.projectId=p.uniqueId AND s.status='Active' AND s.sortOrder<t.sortOrder))
 AND (t.[deferred] IS NULL OR julianday(t.[deferred])<=julianday(:at))
 UNION ALL
 SELECT t.uniqueId FROM reachable r JOIN tasks p ON p.uniqueId=r.id JOIN tasks t ON t.parentId=r.id
 WHERE t.status='Active' AND (t.[deferred] IS NULL OR julianday(t.[deferred])<=julianday(:at))
 AND (p.completionApproach='Parallel' OR NOT EXISTS
 (SELECT 1 FROM tasks s WHERE s.parentId=p.uniqueId AND s.status='Active' AND s.sortOrder<t.sortOrder))
)
SELECT t.* FROM tasks t JOIN reachable r ON r.id=t.uniqueId
WHERE NOT EXISTS (SELECT 1 FROM tasks c WHERE c.parentId=t.uniqueId AND c.status='Active')
ORDER BY t.projectId,t.parentId,t.sortOrder;
