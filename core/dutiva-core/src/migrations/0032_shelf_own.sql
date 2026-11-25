-- 32 — Library's `own` place (ADR-0028, decision 14; shelf_own.rs):
-- chunks and sealed records on a storage server the person runs. `remote`
-- marks a chunk whose sealed bytes are confirmed there; `shelf_own_items`
-- mirrors what this device last saw or pushed of each remote record (its
-- `updated_at`); `shelf_own_tombs` queues a forget until it is pushed.
-- A collection syncs by the same rule, so it gets an `updated_at`.
ALTER TABLE shelf_chunks ADD COLUMN remote INTEGER NOT NULL DEFAULT 0
  CHECK (remote IN (0, 1));

CREATE TABLE shelf_own_items (
  id TEXT PRIMARY KEY,
  at TEXT NOT NULL
) STRICT;

CREATE TABLE shelf_own_tombs (
  id TEXT PRIMARY KEY,
  at TEXT NOT NULL
) STRICT;

ALTER TABLE shelf_collections ADD COLUMN updated_at TEXT NOT NULL DEFAULT '';
