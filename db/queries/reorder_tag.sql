-- Reorder relative to a sibling without changing the parent or assignments.
WITH pair AS (
    SELECT s.uniqueId AS source, a.uniqueId AS anchor, s.parentId
    FROM sidebar_tags s JOIN sidebar_tags a ON s.parentId IS a.parentId
    WHERE s.uniqueId=:tag AND a.uniqueId=:anchor AND s.uniqueId<>a.uniqueId
), siblings AS MATERIALIZED (
    SELECT t.uniqueId, pair.source, pair.anchor,
           row_number() OVER (ORDER BY t.sortOrder, t.name COLLATE NOCASE, t.uuid) AS pos
    FROM sidebar_tags t JOIN pair ON t.parentId IS pair.parentId
), positions AS MATERIALIZED (
    SELECT uniqueId, row_number() OVER (ORDER BY
        CASE WHEN uniqueId=source THEN
            (SELECT pos FROM siblings WHERE uniqueId=anchor)*2 + CASE WHEN :after THEN 1 ELSE -1 END
        ELSE pos*2 END
    ) - 1 AS newPosition
    FROM siblings
)
UPDATE contexts SET sortOrder=positions.newPosition FROM positions
WHERE contexts.uniqueId=positions.uniqueId AND contexts.sortOrder IS NOT positions.newPosition;
