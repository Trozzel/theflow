ALTER TABLE contexts ADD COLUMN sortOrder INTEGER CHECK (sortOrder >= 0);

-- Children of the hidden legacy Inbox context appear at the top level.
CREATE VIEW sidebar_tags AS
SELECT c.uniqueId, c.uuid, c.name, p.uniqueId AS parentId, c.status, c.sortOrder
FROM visible_contexts AS c
LEFT JOIN visible_contexts AS p ON p.uniqueId = c.parentId;

WITH positions AS MATERIALIZED (
    SELECT uniqueId, row_number() OVER (
        PARTITION BY parentId ORDER BY name COLLATE NOCASE, uniqueId
    ) - 1 AS position
    FROM sidebar_tags
)
UPDATE contexts SET sortOrder = positions.position
FROM positions WHERE contexts.uniqueId = positions.uniqueId;
