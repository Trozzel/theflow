-- Parameter: :folder_id. First step of a confirmed recursive folder delete.
-- Detach task children so tasks in the selected projects can be deleted in
-- one statement despite tasks.parentId using ON DELETE RESTRICT.
WITH RECURSIVE folder_tree(folderId) AS (
    SELECT uniqueId FROM folders WHERE uniqueId = :folder_id
    UNION
    SELECT si.folderId
    FROM sidebar_items AS si
    JOIN folder_tree AS parent ON si.parentFolderId = parent.folderId
    WHERE si.folderId IS NOT NULL
)
UPDATE tasks
SET parentId = NULL
WHERE projectId IN (
    SELECT si.projectId
    FROM sidebar_items AS si
    JOIN folder_tree AS f ON si.parentFolderId = f.folderId
    WHERE si.projectId IS NOT NULL
)
  AND parentId IS NOT NULL;
