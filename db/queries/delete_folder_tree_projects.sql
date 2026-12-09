-- Parameter: :folder_id. Run after delete_folder_tree_tasks.sql in the same
-- transaction. Sidebar items cascade; shared repeat schedules are removed
-- only after their last occurrence is deleted.
WITH RECURSIVE folder_tree(folderId) AS (
    SELECT uniqueId FROM folders WHERE uniqueId = :folder_id
    UNION
    SELECT si.folderId
    FROM sidebar_items AS si
    JOIN folder_tree AS parent ON si.parentFolderId = parent.folderId
    WHERE si.folderId IS NOT NULL
)
DELETE FROM projects
WHERE uniqueId IN (
    SELECT si.projectId
    FROM sidebar_items AS si
    JOIN folder_tree AS f ON si.parentFolderId = f.folderId
    WHERE si.projectId IS NOT NULL
);
