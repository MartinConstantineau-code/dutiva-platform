-- 51 — durable client operation identities for journal sync. A retried
-- network send must name the same admission it originally made; a new edit
-- receives a new identity. Existing rows that were already fully sent do
-- not need one until the member changes them.
ALTER TABLE journal_entries ADD COLUMN sync_op_id TEXT;
UPDATE journal_entries
   SET sync_op_id = lower(
         substr(hex(randomblob(4)), 1, 8) || '-' ||
         substr(hex(randomblob(2)), 1, 4) || '-' ||
         substr(hex(randomblob(2)), 1, 4) || '-' ||
         substr(hex(randomblob(2)), 1, 4) || '-' ||
         substr(hex(randomblob(6)), 1, 12)
       )
 WHERE sync_op_id IS NULL;
