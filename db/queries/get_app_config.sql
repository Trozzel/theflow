-- Read the single global configuration row. No parameters.
SELECT defaultCompleteWithLast, timeZone
FROM app_config
WHERE uniqueId = 1;
