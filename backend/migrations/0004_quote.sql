CREATE TABLE quote_releases (
  sequence INTEGER PRIMARY KEY AUTOINCREMENT,
  channel TEXT NOT NULL CHECK (channel IN ('production', 'demo')),
  version TEXT NOT NULL,
  content_hash TEXT NOT NULL,
  price_hash TEXT NOT NULL,
  rules_hash TEXT NOT NULL,
  catalog_version TEXT NOT NULL,
  price_version TEXT NOT NULL,
  rules_version TEXT NOT NULL,
  document TEXT NOT NULL CHECK (json_valid(document)),
  published_by TEXT NOT NULL,
  published_at INTEGER NOT NULL,
  UNIQUE (channel, version)
);
CREATE INDEX quote_releases_latest ON quote_releases(channel, sequence DESC);
CREATE TABLE quote_snapshots (
  id TEXT PRIMARY KEY,
  owner_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  project_id TEXT,
  request_key TEXT NOT NULL,
  release_sequence INTEGER NOT NULL REFERENCES quote_releases(sequence),
  input_json TEXT NOT NULL CHECK (json_valid(input_json)),
  result_json TEXT NOT NULL CHECK (json_valid(result_json)),
  created_at INTEGER NOT NULL,
  UNIQUE (owner_id, request_key),
  FOREIGN KEY (owner_id, project_id) REFERENCES projects(owner_id, id)
);
