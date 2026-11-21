-- 14 — steadying (steady.rs; ADR-0013, Invest): how the holder feels about
-- money each day, kept on this device only and never synced. A NULL
-- feeling is a day the holder chose "show amounts anyway" before
-- answering.
CREATE TABLE money_feelings (
  day           TEXT PRIMARY KEY,
  feeling       TEXT CHECK (feeling IS NULL OR feeling IN ('settled', 'uneasy', 'anxious', 'skipped')),
  amounts_shown INTEGER NOT NULL DEFAULT 0 CHECK (amounts_shown IN (0, 1)),
  updated_at    TEXT NOT NULL
) STRICT;
