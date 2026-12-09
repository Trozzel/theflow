-- Parameters: :parent_folder_id (nullable), :folder_id (nullable),
-- :project_id (nullable), :sort_order. Exactly one owner ID is required.
-- Shift siblings first when inserting before the end, in one transaction.
INSERT INTO sidebar_items (parentFolderId, folderId, projectId, sortOrder)
SELECT :parent_folder_id, :folder_id, :project_id, :sort_order
WHERE (:folder_id IS NOT NULL) <> (:project_id IS NOT NULL)
  AND (:project_id IS NULL OR :project_id <> 1)
  AND (:folder_id IS NULL OR :parent_folder_id IS NOT :folder_id)
  AND :sort_order BETWEEN 0 AND (
      SELECT COUNT(*) FROM sidebar_items
      WHERE parentFolderId IS :parent_folder_id
  )
  AND NOT EXISTS (
      SELECT 1 FROM sidebar_items
      WHERE parentFolderId IS :parent_folder_id
        AND sortOrder = :sort_order
  )
RETURNING uniqueId, parentFolderId, folderId, projectId, sortOrder;
