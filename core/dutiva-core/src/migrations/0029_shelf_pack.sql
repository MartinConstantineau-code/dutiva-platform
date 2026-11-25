-- 29 — shelf@2 (ADR-0029; shelf_pack.rs): an item's format and its sealed
-- manifest, and the chunks this device holds for the library, each kept
-- once whatever how many items list it. A chunk's bytes are never here:
-- the app keeps them sealed, a file per chunk.
ALTER TABLE shelf_items ADD COLUMN format INTEGER NOT NULL DEFAULT 1;
ALTER TABLE shelf_items ADD COLUMN manifest BLOB;

CREATE TABLE shelf_chunks (
  id         BLOB PRIMARY KEY,
  sealed_len INTEGER NOT NULL
) STRICT, WITHOUT ROWID;
