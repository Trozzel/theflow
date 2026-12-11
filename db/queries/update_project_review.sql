-- Marking reviewed starts a new interval today. Changing the interval alone
-- keeps the last review and leaves a never-reviewed project due immediately.
INSERT INTO project_reviews(projectId, intervalDays, lastReviewed, nextReview)
SELECT uniqueId, :days, CASE WHEN :mark THEN :today END,
       CASE WHEN :mark THEN date(:today, '+' || :days || ' days') ELSE :today END
FROM projects
WHERE uniqueId = :project AND uniqueId <> 1 AND status = 'Active'
ON CONFLICT(projectId) DO UPDATE SET
    intervalDays = excluded.intervalDays,
    lastReviewed = coalesce(excluded.lastReviewed, lastReviewed),
    nextReview = coalesce(
        date(coalesce(excluded.lastReviewed, lastReviewed), '+' || :days || ' days'),
        :today
    )
RETURNING uniqueId;
