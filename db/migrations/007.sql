CREATE TABLE project_reviews (
    uniqueId INTEGER PRIMARY KEY,
    uuid TEXT NOT NULL UNIQUE DEFAULT (
      lower(hex(randomblob(4))) || '-' || lower(hex(randomblob(2))) || '-4' ||
      substr(lower(hex(randomblob(2))),2) || '-8' || substr(lower(hex(randomblob(2))),2) ||
      '-' || lower(hex(randomblob(6)))
    ),
    projectId INTEGER NOT NULL UNIQUE REFERENCES projects(uniqueId) ON DELETE CASCADE,
    intervalDays INTEGER NOT NULL CHECK(intervalDays BETWEEN 1 AND 3650),
    lastReviewed TEXT,
    nextReview TEXT NOT NULL
);
