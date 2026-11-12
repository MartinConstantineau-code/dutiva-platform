-- 8 — the journal, Your record and the Sunday letter (Wellness): journal.rs
-- and record.rs. Mirror the server's portal_journal_entries,
-- portal_health_items and portal_mira_letters for what the app reads and
-- edits. A deleted entry or item stays as deleted = 1 until the server has
-- dropped it; `embed` asks the next push to index or withdraw the entry
-- for Mira. No length checks here: the web sets none, and what it wrote
-- must fit; the core limits only what this device writes.
CREATE TABLE journal_entries (
  id         TEXT PRIMARY KEY,
  body       TEXT NOT NULL CHECK (length(trim(body)) > 0),
  shared_at  TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  deleted    INTEGER NOT NULL DEFAULT 0 CHECK (deleted IN (0, 1)),
  embed      INTEGER NOT NULL DEFAULT 0 CHECK (embed IN (0, 1)),
  revision   INTEGER NOT NULL DEFAULT 0,
  sent       INTEGER NOT NULL DEFAULT 0,
  error      TEXT
) STRICT;

CREATE TABLE record_items (
  id          TEXT PRIMARY KEY,
  kind        TEXT NOT NULL
    CHECK (kind IN ('condition', 'medication', 'provider', 'treatment', 'event')),
  title       TEXT NOT NULL CHECK (length(trim(title)) > 0),
  note        TEXT,
  occurred_on TEXT,
  mira_shared INTEGER NOT NULL DEFAULT 0 CHECK (mira_shared IN (0, 1)),
  created_at  TEXT NOT NULL,
  deleted     INTEGER NOT NULL DEFAULT 0 CHECK (deleted IN (0, 1)),
  revision    INTEGER NOT NULL DEFAULT 0,
  sent        INTEGER NOT NULL DEFAULT 0,
  error       TEXT
) STRICT;

CREATE TABLE letters (
  week_key   TEXT PRIMARY KEY,
  lang       TEXT NOT NULL,
  body       TEXT NOT NULL,
  created_at TEXT NOT NULL
) STRICT;
