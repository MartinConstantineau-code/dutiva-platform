-- 36 — a check-up's structure (the thesis principles, D17), its history,
-- and goals' and topics' own fields for changing them (checkups.rs,
-- thesis_spec.rs). Filled on the next sync.
ALTER TABLE checkups ADD COLUMN archetype TEXT;
ALTER TABLE checkups ADD COLUMN drivers TEXT NOT NULL DEFAULT '[]';
ALTER TABLE checkups ADD COLUMN expected_drawdown TEXT;
ALTER TABLE checkups ADD COLUMN not_betting_on TEXT;
ALTER TABLE checkups ADD COLUMN break_rules TEXT NOT NULL DEFAULT '[]';
ALTER TABLE checkups ADD COLUMN drift_rules TEXT NOT NULL DEFAULT '[]';
CREATE TABLE checkup_events (
  id         TEXT PRIMARY KEY,
  thesis_id  TEXT NOT NULL,
  kind       TEXT NOT NULL,
  detail     TEXT NOT NULL,
  created_at TEXT NOT NULL
) STRICT;
CREATE INDEX checkup_events_by_thesis ON checkup_events (thesis_id, created_at);
