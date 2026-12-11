-- Delete children before parents to satisfy the immediate parentId constraint.
WITH RECURSIVE subtree(id, depth) AS (
    SELECT uniqueId, 0 FROM tasks WHERE uuid = :uuid
    UNION ALL
    SELECT t.uniqueId, subtree.depth + 1
    FROM tasks t JOIN subtree ON t.parentId = subtree.id
)
SELECT id FROM subtree ORDER BY depth DESC, id;
