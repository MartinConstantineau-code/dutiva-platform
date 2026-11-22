-- 20 — Tally on the device or the holder's own model (tally_local.rs;
-- Invest; ADR-0015): those conversations live here only, never on
-- Dutiva's server. Wiped on sign-out with the rest of the vault.
CREATE TABLE tally_local_threads (
  id         TEXT PRIMARY KEY,
  title      TEXT NOT NULL,
  updated_at TEXT NOT NULL
) STRICT;
CREATE TABLE tally_local_messages (
  id         TEXT PRIMARY KEY,
  thread_id  TEXT NOT NULL,
  role       TEXT NOT NULL,
  content    TEXT NOT NULL,
  proposals  TEXT,
  created_at TEXT NOT NULL
) STRICT;
CREATE INDEX tally_local_messages_thread ON tally_local_messages (thread_id, created_at);
