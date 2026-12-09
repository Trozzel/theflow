-- Parameters from plan_sidebar_move.sql: :sidebar_item_id,
-- :source_parent_folder_id (nullable), :source_sort_order, :target_sort_order.
-- Use only when source and destination are the same sibling group.
UPDATE sidebar_items
SET sortOrder = CASE
    WHEN :source_sort_order < :target_sort_order THEN sortOrder - 1
    ELSE sortOrder + 1
END
WHERE parentFolderId IS :source_parent_folder_id
  AND uniqueId <> :sidebar_item_id
  AND (
      (:source_sort_order < :target_sort_order
       AND sortOrder > :source_sort_order
       AND sortOrder <= :target_sort_order)
      OR
      (:source_sort_order > :target_sort_order
       AND sortOrder >= :target_sort_order
       AND sortOrder < :source_sort_order)
  );
