UPDATE tasks SET flagged = :flagged
WHERE uuid = :uuid AND status = 'Active' AND flagged <> :flagged;
