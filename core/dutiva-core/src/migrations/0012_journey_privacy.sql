-- 12 — who can see your journey, per part (Wellness): the member's four
-- master switches over what Mira may read — the mood chart (check-ins),
-- milestones (record events), the journal, and Mira's patterns (pattern
-- memories) — beside the per-entry choices (account.rs). A part with no
-- row reads as shared, today's behaviour. Turning a part off withdraws
-- what was shared; the pattern memories withdrawn are kept here, so
-- turning patterns back on restores the ones the member had let Mira
-- read, instead of guessing. Check-ins, journal pages and record events
-- keep their per-entry choice in their own tables, and the gate is
-- applied where sharing leaves the device, so nothing there needs
-- remembering.
CREATE TABLE journey_privacy (
  part    TEXT PRIMARY KEY
    CHECK (part IN ('mood_chart', 'milestones', 'journal', 'patterns')),
  allowed INTEGER NOT NULL CHECK (allowed IN (0, 1))
) STRICT;
CREATE TABLE journey_privacy_withdrawn (
  part    TEXT NOT NULL CHECK (part IN ('mood_chart', 'milestones', 'journal', 'patterns')),
  item_id TEXT NOT NULL,
  PRIMARY KEY (part, item_id)
) STRICT;
