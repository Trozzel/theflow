WITH RECURSIVE subtree(id) AS (
    SELECT :tag
    UNION
    SELECT c.uniqueId FROM contexts c JOIN subtree s ON c.parentId = s.id
)
UPDATE contexts SET sortOrder = CASE
        WHEN (SELECT parentId FROM sidebar_tags WHERE uniqueId=:tag) IS :parent THEN sortOrder
        ELSE (SELECT coalesce(max(sortOrder), -1)+1 FROM sidebar_tags WHERE parentId IS :parent)
    END, parentId = :parent
WHERE uniqueId = :tag
  AND uniqueId IN (SELECT uniqueId FROM visible_contexts)
  AND (:parent IS NULL OR (
      :parent IN (SELECT uniqueId FROM visible_contexts)
      AND :parent NOT IN (SELECT id FROM subtree)
  ))
RETURNING uniqueId;
