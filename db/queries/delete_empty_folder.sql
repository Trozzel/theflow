-- Parameter: :folder_id. Refuse to delete a folder containing sidebar items.
-- Its own sidebar item cascades when foreign_keys is ON. Read that item's
-- parentFolderId and sortOrder first, then close its gap in one transaction.
DELETE FROM folders
WHERE uniqueId = :folder_id
  AND NOT EXISTS (
      SELECT 1 FROM sidebar_items WHERE parentFolderId = :folder_id
  )
RETURNING uniqueId;
