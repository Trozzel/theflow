-- Parameter: :project_id. Inbox (1) and projects with tasks are protected.
-- Its sidebar item cascades. Its repeat schedule is removed by a trigger
-- only when no other occurrence references it.
-- Read the sidebar item's parentFolderId and sortOrder before deleting, then
-- run close_sidebar_gap.sql in the same transaction.
DELETE FROM projects
WHERE uniqueId = :project_id
  AND uniqueId <> 1
  AND NOT EXISTS (
      SELECT 1 FROM tasks WHERE projectId = :project_id
  )
RETURNING uniqueId;
