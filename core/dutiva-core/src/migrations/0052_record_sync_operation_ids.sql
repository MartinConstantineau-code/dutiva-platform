-- 52 — durable client operation identities for Your record sync. The
-- operation is identified before its first server call; a retried network
-- send can never be admitted twice.
ALTER TABLE record_items ADD COLUMN sync_op_id TEXT;
UPDATE record_items
   SET sync_op_id = lower(
         substr(hex(randomblob(4)), 1, 8) || '-' ||
         substr(hex(randomblob(2)), 1, 4) || '-' ||
         substr(hex(randomblob(2)), 1, 4) || '-' ||
         substr(hex(randomblob(2)), 1, 4) || '-' ||
         substr(hex(randomblob(6)), 1, 12)
       )
 WHERE sync_op_id IS NULL;
