-- Parameters from plan_sidebar_move.sql: :sidebar_item_id,
-- :source_parent_folder_id (nullable), :source_sort_order,
-- :target_parent_folder_id (nullable), :target_sort_order.
-- Run after sibling positions have been adjusted in the same transaction.
UPDATE sidebar_items
SET parentFolderId = :target_parent_folder_id,
    sortOrder = :target_sort_order
WHERE uniqueId = :sidebar_item_id
  AND parentFolderId IS :source_parent_folder_id
  AND sortOrder = :source_sort_order
RETURNING uniqueId, parentFolderId, folderId, projectId, sortOrder;
