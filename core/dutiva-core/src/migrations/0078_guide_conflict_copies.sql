-- 78 — a conflicted guide line keeps the authoritative copy last read beside
-- the member's local choice. The copy is device-local resolution evidence,
-- never shown as a second guide line and never written back implicitly.
ALTER TABLE guide_lines ADD COLUMN server_copy_read INTEGER NOT NULL DEFAULT 0
  CHECK (server_copy_read IN (0, 1));
ALTER TABLE guide_lines ADD COLUMN server_copy_section TEXT;
ALTER TABLE guide_lines ADD COLUMN server_copy_kind TEXT;
ALTER TABLE guide_lines ADD COLUMN server_copy_body TEXT;
ALTER TABLE guide_lines ADD COLUMN server_copy_mode TEXT;
ALTER TABLE guide_lines ADD COLUMN server_copy_sort_order INTEGER;
ALTER TABLE guide_lines ADD COLUMN server_copy_source TEXT;
ALTER TABLE guide_lines ADD COLUMN server_copy_affirmed_at TEXT;
ALTER TABLE guide_lines ADD COLUMN server_copy_created_at TEXT;
ALTER TABLE guide_lines ADD COLUMN server_copy_updated_at TEXT;
ALTER TABLE guide_lines ADD COLUMN server_copy_archived_at TEXT;
ALTER TABLE guide_lines ADD COLUMN server_copy_link_type TEXT;
ALTER TABLE guide_lines ADD COLUMN server_copy_link_ref TEXT;
ALTER TABLE guide_lines ADD COLUMN server_copy_pair_id TEXT;
ALTER TABLE guide_lines ADD COLUMN server_copy_provider_include INTEGER;
ALTER TABLE guide_lines ADD COLUMN server_copy_revision INTEGER;
