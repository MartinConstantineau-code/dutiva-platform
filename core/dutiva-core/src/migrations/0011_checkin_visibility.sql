-- 11 — who may read a check-in (Wellness): the member's per-entry
-- choice (S2d), "Just me" or "Mira may read", beside mood, energy and
-- sensory load (checkin.rs). Existing rows keep Mira able to read them
-- (1), as the note was disclosed Mira-readable before the choice.
ALTER TABLE checkins ADD COLUMN mira_reads INTEGER NOT NULL DEFAULT 1 CHECK (mira_reads IN (0, 1));
