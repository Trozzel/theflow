-- These settings describe this device's sync session.
ALTER TABLE sync_state ADD COLUMN automatic INTEGER NOT NULL DEFAULT 0
    CHECK (automatic IN (0, 1));
ALTER TABLE sync_state ADD COLUMN lastSuccess INTEGER;
