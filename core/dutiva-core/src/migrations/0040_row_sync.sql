-- 40 — generic member-owned row replication (row_sync.rs;
-- docs/specs/generic-replication.md). One ordered outbox for rows the
-- member writes offline: the write lands in the product table and here in
-- the same transaction, then sync pushes it with the same row id. A
-- refusal stays with its code; independent rows do not wait behind it.
CREATE TABLE row_outbox (
  seq         INTEGER PRIMARY KEY AUTOINCREMENT,
  table_name  TEXT NOT NULL,
  row_id      TEXT NOT NULL,
  op          TEXT NOT NULL CHECK (op IN ('upsert', 'delete')),
  body        TEXT NOT NULL,
  write_at    TEXT NOT NULL,
  state       TEXT NOT NULL DEFAULT 'pending' CHECK (state IN ('pending', 'rejected')),
  error       TEXT,
  attempts    INTEGER NOT NULL DEFAULT 0
) STRICT;
CREATE INDEX row_outbox_order ON row_outbox (state, seq);
