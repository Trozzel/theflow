-- Parameters: :name, :parent_id (nullable).
INSERT INTO contexts (name, parentId, sortOrder)
SELECT :name, :parent_id, coalesce(max(sortOrder), -1) + 1
FROM sidebar_tags WHERE parentId IS :parent_id
RETURNING uniqueId;
