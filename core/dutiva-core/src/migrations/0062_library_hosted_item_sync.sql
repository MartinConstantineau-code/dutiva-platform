-- 62 — Library hosted item sync state. As with collections, a mutation first
-- marks its desired state dirty inside the encrypted store. Preparing a write
-- then durably stores the random operation id, exact base revision,
-- random-nonce ciphertext and committed object manifest id before the first
-- network call. The server manifest id binds the metadata record to the exact
-- chunk admission it must not precede.
CREATE TABLE shelf_hosted_items (
  id               TEXT PRIMARY KEY,
  dirty            INTEGER NOT NULL CHECK (dirty IN (0, 1)),
  -- 0 is an item-record upsert, 1 removes the item from hosted storage while
  -- keeping device copies, and 2 erases the item everywhere the key holders
  -- can reach. The mode is encrypted inside the delete record; the integer is
  -- local exact-retry state, not plaintext metadata for the server.
  deleted          INTEGER NOT NULL CHECK (deleted IN (0, 1, 2)),
  local_stamp      TEXT NOT NULL,
  mirror_stamp     TEXT NOT NULL DEFAULT '',
  server_revision  INTEGER,
  op_id            TEXT,
  op_write_kind    TEXT,
  op_base_revision INTEGER,
  op_ciphertext    TEXT,
  op_updated_at    TEXT,
  op_manifest_id   TEXT
) STRICT;

-- Items already marked `synced` predate item metadata sync. Marking them
-- dirty only makes them available to a later explicit hosted sync; nothing
-- signs in or sends them. Recently deleted remains part of the upserted item
-- record, so every preexisting row starts as an upsert even when deleted_at is
-- already set.
INSERT INTO shelf_hosted_items (id, dirty, deleted, local_stamp)
SELECT id, 1, 0, updated_at
FROM shelf_items
WHERE place = 'synced';
