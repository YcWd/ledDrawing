ALTER TABLE quote_snapshots ADD COLUMN pinned_at INTEGER;
ALTER TABLE quote_snapshots ADD COLUMN deleted_at INTEGER;
CREATE INDEX quote_snapshots_history
  ON quote_snapshots(owner_id, price_role, pinned_at DESC, created_at DESC, id DESC)
  WHERE deleted_at IS NULL;
