-- 49 — durable client operation identities for server-ordered row sync.
-- Existing pending operations receive random UUID-shaped identities; new
-- operations are identified when they are queued so a retried network send
-- can never be admitted twice.
ALTER TABLE row_outbox ADD COLUMN op_id TEXT;
UPDATE row_outbox
   SET op_id = lower(
         substr(hex(randomblob(4)), 1, 8) || '-' ||
         substr(hex(randomblob(2)), 1, 4) || '-' ||
         substr(hex(randomblob(2)), 1, 4) || '-' ||
         substr(hex(randomblob(2)), 1, 4) || '-' ||
         substr(hex(randomblob(6)), 1, 12)
       )
 WHERE op_id IS NULL;
CREATE INDEX IF NOT EXISTS row_outbox_operation ON row_outbox (op_id);
