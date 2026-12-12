-- A sync cursor belongs to the HTTPS service that issued it.
ALTER TABLE sync_state ADD COLUMN serverUrl TEXT;
