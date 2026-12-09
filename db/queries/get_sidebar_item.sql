-- Parameter: :sidebar_item_id. Use before an owner deletion to close its gap.
SELECT uniqueId, parentFolderId, folderId, projectId, sortOrder
FROM sidebar_items
WHERE uniqueId = :sidebar_item_id;
