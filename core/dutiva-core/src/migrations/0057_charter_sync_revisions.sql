-- 57 — server-owned revisions on the device's Charter copies. For a clean
-- row this is the server's current revision; while draft edits are unsent it
-- remains the revision those edits were made from, so a server change in the
-- meantime is a conflict rather than silent overwrite authority.
ALTER TABLE charters ADD COLUMN sync_revision INTEGER;
