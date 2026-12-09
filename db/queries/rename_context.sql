-- Parameters: :context_id, :name.
UPDATE contexts
SET name = :name,
    modified = strftime('%Y-%m-%dT%H:%M:%SZ','now')
WHERE uniqueId = :context_id
RETURNING uniqueId, name, modified;
