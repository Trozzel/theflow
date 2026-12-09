-- Parameters: :parent_folder_id (nullable), :sort_order.
-- Use before inserting at a non-append position, in the same transaction.
UPDATE sidebar_items
SET sortOrder = sortOrder + 1
WHERE parentFolderId IS :parent_folder_id
  AND sortOrder >= :sort_order;
