-- Parameter: :name. Create its sidebar item in the same transaction.
INSERT INTO folders (name)
VALUES (:name)
RETURNING uniqueId;
