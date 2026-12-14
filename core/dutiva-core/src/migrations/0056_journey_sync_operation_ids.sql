-- 56 — durable client operation identities for journey-consent sync. Each
-- switch carries its own identity, so a retried network send names the same
-- admission and a later tap cannot be mistaken for that retry.
ALTER TABLE journey_privacy ADD COLUMN revision INTEGER NOT NULL DEFAULT 1;
ALTER TABLE journey_privacy ADD COLUMN sync_op_id TEXT;
UPDATE journey_privacy
   SET sync_op_id = lower(
         substr(hex(randomblob(4)), 1, 8) || '-' ||
         substr(hex(randomblob(2)), 1, 4) || '-' ||
         substr(hex(randomblob(2)), 1, 4) || '-' ||
         substr(hex(randomblob(2)), 1, 4) || '-' ||
         substr(hex(randomblob(6)), 1, 12)
       )
 WHERE sync_op_id IS NULL;
