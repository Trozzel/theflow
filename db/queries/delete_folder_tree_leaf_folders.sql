-- Parameter: :folder_id. Run repeatedly after deleting the tree's projects.
-- Each call deletes every current leaf folder in the selected subtree.
-- Stop once the original folder has been deleted. Folder sidebar rows cascade.
WITH RECURSIVE folder_tree(folderId) AS (
    SELECT uniqueId FROM folders WHERE uniqueId = :folder_id
    UNION
    SELECT si.folderId
    FROM sidebar_items AS si
    JOIN folder_tree AS parent ON si.parentFolderId = parent.folderId
    WHERE si.folderId IS NOT NULL
)
DELETE FROM folders
WHERE uniqueId IN (
    SELECT folderId
    FROM folder_tree AS f
    WHERE NOT EXISTS (
        SELECT 1 FROM sidebar_items AS child
        WHERE child.parentFolderId = f.folderId
    )
)
RETURNING uniqueId;
