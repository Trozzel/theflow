UPDATE app_config
SET locale = :locale,
    dueMinutes = :due_minutes,
    deferredMinutes = :deferred_minutes,
    textSize = :text_size,
    enterCreatesNext = :enter_creates_next
WHERE uniqueId = 1;
