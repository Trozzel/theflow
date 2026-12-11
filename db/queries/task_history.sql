SELECT tasks.*, p.name AS projectName FROM tasks
JOIN projects p ON tasks.projectId = p.uniqueId
WHERE tasks.status IN ('Completed', 'Dropped')
ORDER BY tasks.modified DESC, tasks.uniqueId DESC;
