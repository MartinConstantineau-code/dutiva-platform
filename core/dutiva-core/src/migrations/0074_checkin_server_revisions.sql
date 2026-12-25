-- 74 — server-issued check-in synchronization authority. Content and day
-- mode are independent queues sharing one physical row, so their revisions
-- live beside the row rather than disappearing when a mode-only row is
-- cleared. The check-in row also keeps the mode refusal separately from a
-- content refusal.
CREATE TABLE checkin_sync_states (
  day                 TEXT PRIMARY KEY,  -- the member's own YYYY-MM-DD
  server_revision     INTEGER,           -- authoritative content revision
  mode_server_revision INTEGER           -- authoritative day-mode revision
) STRICT;
ALTER TABLE checkins ADD COLUMN mode_error TEXT;
