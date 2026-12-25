-- 55 — durable client operation identities for field-guide line and
-- section-consent sync. A retried network send names the same admission;
-- a new edit, archive, restore or consent change receives a new identity.
ALTER TABLE guide_lines ADD COLUMN sync_op_id TEXT;
ALTER TABLE guide_sections ADD COLUMN sync_op_id TEXT;
UPDATE guide_lines
   SET sync_op_id = lower(
         substr(hex(randomblob(4)), 1, 8) || '-' ||
         substr(hex(randomblob(2)), 1, 4) || '-' ||
         substr(hex(randomblob(2)), 1, 4) || '-' ||
         substr(hex(randomblob(2)), 1, 4) || '-' ||
         substr(hex(randomblob(6)), 1, 12)
       )
 WHERE sync_op_id IS NULL;
UPDATE guide_sections
   SET sync_op_id = lower(
         substr(hex(randomblob(4)), 1, 8) || '-' ||
         substr(hex(randomblob(2)), 1, 4) || '-' ||
         substr(hex(randomblob(2)), 1, 4) || '-' ||
         substr(hex(randomblob(2)), 1, 4) || '-' ||
         substr(hex(randomblob(6)), 1, 12)
       )
 WHERE sync_op_id IS NULL;
