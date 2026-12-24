-- 54 — durable client operation identities for check-in content and
-- day-mode sync. They are independent queues, so each carries its own
-- operation identity; a retried network send names the admission it made.
ALTER TABLE checkins ADD COLUMN sync_op_id TEXT;
ALTER TABLE checkins ADD COLUMN mode_sync_op_id TEXT;
UPDATE checkins
   SET sync_op_id = lower(
         substr(hex(randomblob(4)), 1, 8) || '-' ||
         substr(hex(randomblob(2)), 1, 4) || '-' ||
         substr(hex(randomblob(2)), 1, 4) || '-' ||
         substr(hex(randomblob(2)), 1, 4) || '-' ||
         substr(hex(randomblob(6)), 1, 12)
       )
 WHERE sync_op_id IS NULL;
UPDATE checkins
   SET mode_sync_op_id = lower(
         substr(hex(randomblob(4)), 1, 8) || '-' ||
         substr(hex(randomblob(2)), 1, 4) || '-' ||
         substr(hex(randomblob(2)), 1, 4) || '-' ||
         substr(hex(randomblob(2)), 1, 4) || '-' ||
         substr(hex(randomblob(6)), 1, 12)
       )
 WHERE mode_sync_op_id IS NULL;
