-- Parameters: :name, :parent_id (nullable).
INSERT INTO contexts (name, parentId)
VALUES (:name, :parent_id)
RETURNING uniqueId;
