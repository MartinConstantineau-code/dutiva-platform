-- 77 — a conflicted record row keeps the authoritative copy last read beside
-- the member's local choice. The copy is device-local resolution evidence,
-- never shown as a second record item and never written back implicitly.
ALTER TABLE record_items ADD COLUMN server_copy_read INTEGER NOT NULL DEFAULT 0
  CHECK (server_copy_read IN (0, 1));
ALTER TABLE record_items ADD COLUMN server_copy_kind TEXT;
ALTER TABLE record_items ADD COLUMN server_copy_title TEXT;
ALTER TABLE record_items ADD COLUMN server_copy_note TEXT;
ALTER TABLE record_items ADD COLUMN server_copy_occurred_on TEXT;
ALTER TABLE record_items ADD COLUMN server_copy_mira_shared INTEGER;
ALTER TABLE record_items ADD COLUMN server_copy_created_at TEXT;
ALTER TABLE record_items ADD COLUMN server_copy_revision INTEGER;
