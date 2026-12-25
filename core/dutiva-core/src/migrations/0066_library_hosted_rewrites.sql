-- 66 — durable hosted rewrite operations. A recompacted chunk's replacement
-- ciphertext and random operation id are written before the first rewrite
-- network use, so a crash or lost answer can exact-retry the same server
-- operation instead of treating a partly written local file as a new chunk.
-- The row is ciphertext owned by that chunk and cascades with it.
CREATE TABLE shelf_hosted_rewrites (
  chunk_id     BLOB PRIMARY KEY REFERENCES shelf_chunks (id) ON DELETE CASCADE,
  operation_id TEXT NOT NULL,
  sealed_len   INTEGER NOT NULL CHECK (sealed_len BETWEEN 43 AND 262186),
  ciphertext   BLOB NOT NULL,
  CHECK (length(ciphertext) = sealed_len)
) STRICT, WITHOUT ROWID;
