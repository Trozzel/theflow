ALTER TABLE tasks ADD COLUMN notes TEXT
    CHECK (notes IS NULL OR typeof(notes) = 'text');
ALTER TABLE projects ADD COLUMN notes TEXT
    CHECK (notes IS NULL OR typeof(notes) = 'text');
