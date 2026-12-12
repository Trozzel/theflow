ALTER TABLE app_config ADD COLUMN enterCreatesNext INTEGER NOT NULL DEFAULT 0
    CHECK (enterCreatesNext IN (0, 1));
