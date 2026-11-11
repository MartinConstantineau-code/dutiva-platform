-- 4 — the field guide (Wellness): the member's lines, which sections Mira
-- may read, and the day's mode queued on its own (guide.rs, checkin.rs).
-- Mirrors the server's portal_guide_lines and portal_guide_sections
-- (Wellness repo, 20261108000000_field_guide.sql) for what the app edits.
CREATE TABLE guide_lines (
  id          TEXT PRIMARY KEY,
  section     TEXT NOT NULL CHECK (section IN ('s1','s2','s3','s4','s5','s6','s7','s8','s9')),
  kind        TEXT NOT NULL CHECK (kind IN ('sign','move','reason','note','letter')),
  body        TEXT NOT NULL CHECK (length(trim(body)) > 0 AND length(body) <= 4000),
  mode        TEXT CHECK (mode IN ('full','steady','low')),
  sort_order  INTEGER NOT NULL DEFAULT 0,
  source      TEXT NOT NULL DEFAULT 'member' CHECK (source IN ('member','mira_proposed')),
  affirmed_at TEXT NOT NULL,
  created_at  TEXT NOT NULL,
  updated_at  TEXT NOT NULL,
  archived_at TEXT,
  revision    INTEGER NOT NULL DEFAULT 0,  -- bumped by each change here
  sent        INTEGER NOT NULL DEFAULT 0,  -- the revision the server has
  error       TEXT,                        -- the server's refusal of the latest
  -- The hard-day card is the member's alone: Mira never writes there.
  CHECK (NOT (section = 's6' AND source = 'mira_proposed'))
) STRICT;
CREATE INDEX guide_lines_by_section ON guide_lines (section, sort_order, created_at);

CREATE TABLE guide_sections (
  section        TEXT PRIMARY KEY CHECK (section IN ('s1','s2','s3','s4','s5','s6','s7','s8','s9')),
  mira_shared_at TEXT,
  revision       INTEGER NOT NULL DEFAULT 0,
  sent           INTEGER NOT NULL DEFAULT 0,
  error          TEXT,
  -- Mira never reads the hard-day card.
  CHECK (section <> 's6' OR mira_shared_at IS NULL)
) STRICT;

-- The day's mode, picked on Today, goes out on its own: it never carries
-- the check-in's words, and the words never carry it.
ALTER TABLE checkins ADD COLUMN mode_revision INTEGER NOT NULL DEFAULT 0;
ALTER TABLE checkins ADD COLUMN mode_sent INTEGER NOT NULL DEFAULT 0;
