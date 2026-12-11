-- Parameter: :context_id. Avoid silently clearing context from tasks or
-- projects, or reparenting child contexts through ON DELETE SET DEFAULT.
DELETE FROM contexts
WHERE uniqueId = :context_id
  AND NOT EXISTS (
      SELECT 1 FROM task_contexts WHERE contextId = :context_id
  )
  AND NOT EXISTS (
      SELECT 1 FROM projects WHERE contextId = :context_id
  )
  AND NOT EXISTS (
      SELECT 1 FROM contexts AS child WHERE child.parentId = :context_id
  )
RETURNING uniqueId;
