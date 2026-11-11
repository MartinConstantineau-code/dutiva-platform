-- 3 — the daily check-in (Wellness): one row per calendar day, the device's
-- recent days and the saves the server does not have yet (checkin.rs).
CREATE TABLE checkins (
  day        TEXT PRIMARY KEY,                               -- YYYY-MM-DD, the member's own day
  mood       INTEGER CHECK (mood BETWEEN 1 AND 5),
  energy     INTEGER CHECK (energy BETWEEN 1 AND 5),
  note       TEXT,
  day_mode   TEXT CHECK (day_mode IN ('full', 'steady', 'low')),
  updated_at TEXT NOT NULL,
  revision   INTEGER NOT NULL DEFAULT 0,                     -- bumped by each save here
  sent       INTEGER NOT NULL DEFAULT 0,                     -- the revision the server has
  error      TEXT                                            -- the server's refusal of the latest
) STRICT;
