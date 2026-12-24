-- 71 — authoritative server revisions for field-guide lines and section
-- consent rows. They are synchronization metadata, never member-editable
-- facts. Rows written before these columns existed reconcile clean state
-- from the server pull; a legacy row whose base is still unknown cannot
-- silently overwrite an existing server row through the conditional RPCs.
ALTER TABLE guide_lines ADD COLUMN server_revision INTEGER;
ALTER TABLE guide_sections ADD COLUMN server_revision INTEGER;
