-- 60 — Library hosted collection sync state. A mutation first marks its
-- desired state dirty inside the encrypted store. When sync prepares a write,
-- it durably stores that write's random operation id, exact base revision and
-- random-nonce ciphertext before the first network call; an uncertain retry
-- is therefore byte-for-byte the same operation. Server revisions and the
-- feed cursor are server admission order, never device time.
CREATE TABLE shelf_hosted_collections (
  id               TEXT PRIMARY KEY,
  name             TEXT NOT NULL,
  created_at       TEXT NOT NULL,
  dirty            INTEGER NOT NULL CHECK (dirty IN (0, 1)),
  deleted          INTEGER NOT NULL CHECK (deleted IN (0, 1)),
  local_stamp      TEXT NOT NULL,
  mirror_stamp     TEXT NOT NULL DEFAULT '',
  server_revision  INTEGER,
  op_id            TEXT,
  op_write_kind    TEXT,
  op_base_revision INTEGER,
  op_ciphertext    TEXT,
  op_updated_at    TEXT
) STRICT;

CREATE TABLE shelf_hosted_cursor (
  one    INTEGER PRIMARY KEY CHECK (one = 1),
  cursor INTEGER NOT NULL DEFAULT 0
) STRICT;
INSERT INTO shelf_hosted_cursor (one, cursor) VALUES (1, 0);

-- Collections already in the vault predate hosted sync. They are private
-- ciphertext when hosted, and marking them dirty here only makes them
-- available to a later explicit hosted sync; nothing signs in or sends them.
INSERT INTO shelf_hosted_collections (
  id, name, created_at, dirty, deleted, local_stamp
)
SELECT id, name, created_at, 1, 0, updated_at FROM shelf_collections;
