-- Depth-first display order, shared by the sidebar and grouped tag view.
WITH RECURSIVE siblings AS (
    SELECT *, row_number() OVER (
        PARTITION BY parentId ORDER BY sortOrder, name COLLATE NOCASE, uuid
    ) AS position FROM sidebar_tags
), tree AS (
    SELECT *, printf('%020d', position) AS path FROM siblings WHERE parentId IS NULL
    UNION ALL
    SELECT s.*, t.path || '/' || printf('%020d', s.position)
    FROM siblings s JOIN tree t ON s.parentId = t.uniqueId
)
SELECT uniqueId, name, parentId, status FROM tree ORDER BY path;
