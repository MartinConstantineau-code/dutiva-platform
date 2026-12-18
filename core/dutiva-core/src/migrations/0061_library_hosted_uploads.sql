-- 61 — durable hosted object-upload sessions. `open_upload` is exact-only
-- under its random operation id, so that id is written before its first
-- network use. Chunk rows are completion evidence for this device only; the
-- server's manifest and object ledger remain authority. Rows deliberately
-- have no item foreign key: deleting an item must not erase evidence of an
-- upload operation whose network effect is uncertain. A manifest expiry or
-- abort is terminal and lets the client replace the whole session under a new
-- operation id, never mutate an already-sent one.
CREATE TABLE shelf_hosted_uploads (
  item_id            TEXT PRIMARY KEY,
  operation_id       TEXT NOT NULL,
  manifest_id        TEXT,
  expected_chunks    INTEGER NOT NULL CHECK (expected_chunks >= 0),
  total_sealed_bytes INTEGER NOT NULL CHECK (total_sealed_bytes >= 0),
  committed          INTEGER NOT NULL DEFAULT 0 CHECK (committed IN (0, 1))
) STRICT;

CREATE TABLE shelf_hosted_upload_chunks (
  item_id      TEXT NOT NULL,
  chunk_id     TEXT NOT NULL,
  sealed_bytes INTEGER NOT NULL CHECK (sealed_bytes BETWEEN 43 AND 262186),
  completed    INTEGER NOT NULL DEFAULT 0 CHECK (completed IN (0, 1)),
  PRIMARY KEY (item_id, chunk_id)
) STRICT;
