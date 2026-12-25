-- 73 — authoritative server revisions for habit-tick state, including an
-- intentionally absent tick. They are synchronization metadata, never
-- member-editable facts. A clean row written before this column existed
-- reconciles it from the server pull; without that absent-state base, a
-- stale untick or retick cannot silently overwrite another device's write.
ALTER TABLE habit_logs ADD COLUMN server_revision INTEGER;
