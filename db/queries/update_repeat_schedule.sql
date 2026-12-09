-- Parameters: :schedule_id, :rrule_set, :schedule_mode, :based_on_date,
-- :remaining_completions (nullable). One update changes the shared series.
-- Rust validates the complete RRuleSet. A trigger rejects a basedOnDate
-- change if any linked occurrence lacks that date.
UPDATE repeat_schedules
SET rruleSet = :rrule_set,
    scheduleMode = :schedule_mode,
    basedOnDate = :based_on_date,
    remainingCompletions = :remaining_completions
WHERE uniqueId = :schedule_id
RETURNING uniqueId, rruleSet, scheduleMode, basedOnDate,
          remainingCompletions;
