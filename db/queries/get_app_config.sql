-- Read the single global configuration row. No parameters.
SELECT defaultCompleteWithLast, timeZone, locale, dueMinutes, deferredMinutes,
       textSize, enterCreatesNext
FROM app_config
WHERE uniqueId = 1;
