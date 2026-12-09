-- Parameters: :rrule_set (complete RFC 5545 text), :schedule_mode,
-- :based_on_date, :remaining_completions (nullable).
-- Parse/validate the RRuleSet in Rust. In one transaction, create this row
-- and attach its first task or project with link_*_repeat_schedule.sql.
INSERT INTO repeat_schedules
    (rruleSet, scheduleMode, basedOnDate, remainingCompletions)
SELECT :rrule_set, :schedule_mode, :based_on_date, :remaining_completions
WHERE :remaining_completions IS NULL OR :remaining_completions > 0
RETURNING uniqueId;
