ALTER TABLE app_config ADD COLUMN appearance TEXT NOT NULL DEFAULT 'system'
    CHECK (appearance IN ('system', 'light', 'dark'));
