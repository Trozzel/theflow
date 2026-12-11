-- Only original actions undone since this migration are eligible for redo.
ALTER TABLE journal ADD COLUMN redoUndoSeq INTEGER REFERENCES journal(seq);
