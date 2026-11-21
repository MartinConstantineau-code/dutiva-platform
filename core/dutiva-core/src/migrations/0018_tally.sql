-- 18 — Tally as the device last read her (tally.rs; Invest): the
-- holder's conversations, their messages, and the review inbox. A copy of
-- the server's rows, replaced whole on every sync and wiped on sign-out;
-- a turn lands here only once the server has filed it.
CREATE TABLE tally_threads (
  id         TEXT PRIMARY KEY,
  title      TEXT,
  closed_at  TEXT,
  updated_at TEXT NOT NULL
) STRICT;
CREATE TABLE tally_messages (
  id            TEXT PRIMARY KEY,
  thread_id     TEXT NOT NULL,
  role          TEXT NOT NULL,
  content       TEXT NOT NULL,
  action        TEXT,
  action_undone INTEGER NOT NULL,
  sources       TEXT,
  feedback      TEXT,
  created_at    TEXT NOT NULL
) STRICT;
CREATE INDEX tally_messages_thread ON tally_messages (thread_id, created_at);
CREATE TABLE tally_suggestions (
  id         TEXT PRIMARY KEY,
  kind       TEXT NOT NULL,
  title      TEXT NOT NULL,
  title_fr   TEXT,
  payload    TEXT NOT NULL,
  created_at TEXT NOT NULL
) STRICT;
