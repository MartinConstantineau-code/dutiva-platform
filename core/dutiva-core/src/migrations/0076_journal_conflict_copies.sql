-- 76 — a conflicted journal row keeps the authoritative copy last read beside
-- the member's local words. The copy is device-local resolution evidence,
-- never shown as a second journal entry and never written back implicitly.
ALTER TABLE journal_entries ADD COLUMN server_copy_read INTEGER NOT NULL DEFAULT 0
  CHECK (server_copy_read IN (0, 1));
ALTER TABLE journal_entries ADD COLUMN server_copy_body TEXT;
ALTER TABLE journal_entries ADD COLUMN server_copy_shared_at TEXT;
ALTER TABLE journal_entries ADD COLUMN server_copy_created_at TEXT;
ALTER TABLE journal_entries ADD COLUMN server_copy_local_day TEXT;
ALTER TABLE journal_entries ADD COLUMN server_copy_updated_at TEXT;
ALTER TABLE journal_entries ADD COLUMN server_copy_revision INTEGER;
