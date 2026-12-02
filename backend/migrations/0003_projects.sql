CREATE TABLE projects (
  owner_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  id TEXT NOT NULL,
  name TEXT NOT NULL,
  format_version INTEGER NOT NULL CHECK (format_version > 0),
  file_version INTEGER NOT NULL CHECK (file_version > 0),
  object_key TEXT NOT NULL UNIQUE,
  fingerprint TEXT NOT NULL,
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (owner_id, id)
);
