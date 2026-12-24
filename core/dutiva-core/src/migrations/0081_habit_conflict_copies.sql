-- 81 — conflicted habit rows and per-day tick rows keep the authoritative
-- copies last read beside the member's local values. The copies are
-- device-local resolution evidence, never shown as extra habits or answers
-- and never written back implicitly. Habit rows and tick rows are independent
-- synchronization groups even when they share one public Habits row.
ALTER TABLE habits ADD COLUMN habit_copy_read INTEGER NOT NULL DEFAULT 0
  CHECK (habit_copy_read IN (0, 1));
ALTER TABLE habits ADD COLUMN habit_copy_name TEXT;
ALTER TABLE habits ADD COLUMN habit_copy_small_version TEXT;
ALTER TABLE habits ADD COLUMN habit_copy_sort_order INTEGER;
ALTER TABLE habits ADD COLUMN habit_copy_created_at TEXT;
ALTER TABLE habits ADD COLUMN habit_copy_archived_at TEXT;
ALTER TABLE habits ADD COLUMN habit_copy_revision INTEGER;

ALTER TABLE habit_logs ADD COLUMN tick_copy_read INTEGER NOT NULL DEFAULT 0
  CHECK (tick_copy_read IN (0, 1));
ALTER TABLE habit_logs ADD COLUMN tick_copy_present INTEGER
  CHECK (tick_copy_present IN (0, 1));
ALTER TABLE habit_logs ADD COLUMN tick_copy_revision INTEGER;
