-- 45 — collections made before the `own` place existed had no sync
-- stamp: migration 32 filled the new column with ''. Their creation
-- stamp is the only truthful ordering stamp they have, so it becomes
-- the sync stamp; without it they would never push (shelf_own.rs).
UPDATE shelf_collections SET updated_at = created_at WHERE updated_at = '';
