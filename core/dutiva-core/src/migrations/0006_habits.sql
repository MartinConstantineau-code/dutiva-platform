-- 6 — habits (Wellness): small kindnesses ticked on the day they happen
-- (habits.rs). Mirrors the server's portal_habits and portal_habit_logs
-- for what the app edits. A tick that was taken back stays as done = 0
-- until the server has dropped it.
CREATE TABLE habits (
  id            TEXT PRIMARY KEY,
  name          TEXT NOT NULL CHECK (length(trim(name)) > 0 AND length(name) <= 200),
  small_version TEXT CHECK (small_version IS NULL OR length(small_version) <= 200),
  sort_order    INTEGER NOT NULL DEFAULT 0,
  created_at    TEXT NOT NULL,
  archived_at   TEXT,
  revision      INTEGER NOT NULL DEFAULT 0,
  sent          INTEGER NOT NULL DEFAULT 0,
  error         TEXT
) STRICT;

CREATE TABLE habit_logs (
  habit_id TEXT NOT NULL,
  day      TEXT NOT NULL,
  done     INTEGER NOT NULL CHECK (done IN (0, 1)),
  revision INTEGER NOT NULL DEFAULT 0,
  sent     INTEGER NOT NULL DEFAULT 0,
  error    TEXT,
  PRIMARY KEY (habit_id, day)
) STRICT;
