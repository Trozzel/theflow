-- Parameters: :parent_folder_id (nullable), :removed_sort_order.
-- Use after deleting an item or when moving it to a different parent.
UPDATE sidebar_items
SET sortOrder = sortOrder - 1
WHERE parentFolderId IS :parent_folder_id
  AND sortOrder > :removed_sort_order;
