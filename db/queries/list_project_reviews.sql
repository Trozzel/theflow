-- :today is the local calendar date in the selected time zone.
SELECT p.uniqueId, p.name, coalesce(r.intervalDays, 7) AS intervalDays,
       r.lastReviewed, coalesce(r.nextReview, :today) AS nextReview
FROM projects AS p
LEFT JOIN project_reviews AS r ON r.projectId = p.uniqueId
WHERE p.uniqueId <> 1 AND p.status = 'Active'
ORDER BY nextReview, p.name COLLATE NOCASE, p.uniqueId;
