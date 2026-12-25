-- 80 — conflicted check-in content and day-mode column groups keep the
-- authoritative copies last read beside the member's local values. The copies
-- are device-local resolution evidence, never shown as extra check-ins and
-- never written back implicitly. They are independent because the two column
-- groups synchronize independently over one legacy physical row.
ALTER TABLE checkins ADD COLUMN content_copy_read INTEGER NOT NULL DEFAULT 0
  CHECK (content_copy_read IN (0, 1));
ALTER TABLE checkins ADD COLUMN content_copy_mood INTEGER
  CHECK (content_copy_mood BETWEEN 1 AND 5);
ALTER TABLE checkins ADD COLUMN content_copy_energy INTEGER
  CHECK (content_copy_energy BETWEEN 1 AND 5);
ALTER TABLE checkins ADD COLUMN content_copy_sensory_load INTEGER
  CHECK (content_copy_sensory_load BETWEEN 1 AND 5);
ALTER TABLE checkins ADD COLUMN content_copy_mira_reads INTEGER
  CHECK (content_copy_mira_reads IN (0, 1));
ALTER TABLE checkins ADD COLUMN content_copy_note TEXT;
ALTER TABLE checkins ADD COLUMN content_copy_revision INTEGER;
ALTER TABLE checkins ADD COLUMN mode_copy_read INTEGER NOT NULL DEFAULT 0
  CHECK (mode_copy_read IN (0, 1));
ALTER TABLE checkins ADD COLUMN mode_copy_mode TEXT
  CHECK (mode_copy_mode IN ('full', 'steady', 'low'));
ALTER TABLE checkins ADD COLUMN mode_copy_revision INTEGER;
