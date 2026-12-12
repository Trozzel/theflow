ALTER TABLE app_config ADD COLUMN locale TEXT;
ALTER TABLE app_config ADD COLUMN dueMinutes INTEGER NOT NULL DEFAULT 990
    CHECK (typeof(dueMinutes) = 'integer' AND dueMinutes BETWEEN 0 AND 1439);
ALTER TABLE app_config ADD COLUMN deferredMinutes INTEGER NOT NULL DEFAULT 360
    CHECK (typeof(deferredMinutes) = 'integer' AND deferredMinutes BETWEEN 0 AND 1439);
ALTER TABLE app_config ADD COLUMN textSize INTEGER NOT NULL DEFAULT 100
    CHECK (textSize IN (90, 100, 115, 130));
