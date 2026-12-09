-- Parameter: :folder_id. Run after detach_folder_tree_tasks.sql in the same
-- transaction. Shared repeat schedules survive while any occurrence remains.
WITH RECURSIVE folder_tree(folderId) AS (
    SELECT uniqueId FROM folders WHERE uniqueId = :folder_id
    UNION
    SELECT si.folderId
    FROM sidebar_items AS si
    JOIN folder_tree AS parent ON si.parentFolderId = parent.folderId
    WHERE si.folderId IS NOT NULL
)
DELETE FROM tasks
WHERE projectId IN (
    SELECT si.projectId
    FROM sidebar_items AS si
    JOIN folder_tree AS f ON si.parentFolderId = f.folderId
    WHERE si.projectId IS NOT NULL
);
