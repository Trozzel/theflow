-- Parameter: :folder_id. Read the target folder's sidebar position before
-- deleting it; a missing row rejects an incomplete or invalid folder.
SELECT uniqueId, parentFolderId, sortOrder
FROM sidebar_items
WHERE folderId = :folder_id;
