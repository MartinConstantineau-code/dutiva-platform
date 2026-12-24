-- 50 — the member-local calendar day captured when a journal entry is
-- written (journal.rs). UTC alone cannot reconstruct that day after travel
-- or a daylight-saving change. Existing rows stay null: guessing them now
-- would invent a date, so only they use the legacy current-offset fallback.
ALTER TABLE journal_entries ADD COLUMN local_day TEXT
  CHECK (local_day IS NULL OR (length(local_day) = 10 AND local_day GLOB '????-??-??'));
