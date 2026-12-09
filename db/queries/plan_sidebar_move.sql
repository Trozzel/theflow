-- Parameters: :sidebar_item_id, :target_parent_folder_id (nullable),
-- :target_sort_order. The target position is measured after removing the item
-- from its current sibling list. No row means the move is invalid.
WITH RECURSIVE folder_subtree(folderId) AS (
    SELECT folderId
    FROM sidebar_items
    WHERE uniqueId = :sidebar_item_id AND folderId IS NOT NULL
    UNION
    SELECT child.folderId
    FROM sidebar_items AS child
    JOIN folder_subtree AS parent ON child.parentFolderId = parent.folderId
    WHERE child.folderId IS NOT NULL
), candidate AS (
    SELECT si.uniqueId AS sidebarItemId,
           si.parentFolderId AS sourceParentFolderId,
           si.sortOrder AS sourceSortOrder,
           :target_parent_folder_id AS targetParentFolderId,
           :target_sort_order AS targetSortOrder,
           (si.parentFolderId IS :target_parent_folder_id) AS sameGroup
    FROM sidebar_items AS si
    WHERE si.uniqueId = :sidebar_item_id
)
SELECT c.*
FROM candidate AS c
WHERE (c.targetParentFolderId IS NULL OR EXISTS (
    SELECT 1 FROM folders WHERE uniqueId = c.targetParentFolderId
))
  AND NOT EXISTS (
      SELECT 1 FROM folder_subtree
      WHERE folderId = c.targetParentFolderId
  )
  AND c.targetSortOrder BETWEEN 0 AND (
      SELECT COUNT(*) - c.sameGroup
      FROM sidebar_items
      WHERE parentFolderId IS c.targetParentFolderId
  );
