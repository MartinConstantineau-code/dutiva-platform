-- 47 — Press organization closing (press.rs; ADR-0022 decision 1): the
-- door keeps a closing membership so its owner can take the closing back
-- before the purge day, while work in it is closed.
ALTER TABLE press_memberships ADD COLUMN closing INTEGER NOT NULL DEFAULT 0;
ALTER TABLE press_memberships ADD COLUMN purge_after TEXT;
