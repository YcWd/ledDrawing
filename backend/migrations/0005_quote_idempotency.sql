ALTER TABLE quote_snapshots ADD COLUMN request_hash TEXT;
ALTER TABLE quote_snapshots ADD COLUMN price_role TEXT CHECK (price_role IN ('member', 'admin'));
