-- Parameters: :schedule_id, :rrule_set (complete RFC 5545 text).
-- Use when FromCompletion changes DTSTART. This leaves the completion
-- balance untouched after the status-transition trigger has updated it.
-- Parse/validate the RRuleSet in Rust before storing it.
UPDATE repeat_schedules
SET rruleSet = :rrule_set
WHERE uniqueId = :schedule_id
RETURNING uniqueId, rruleSet, remainingCompletions;
