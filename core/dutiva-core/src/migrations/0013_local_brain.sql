-- 13 — Mira with the member's own model (local.rs; ADR-0012): the
-- conversations kept here, never on the product's server. A message's
-- `crisis` marks the fixed reply to a crisis turn; `signal` is the
-- member's thumbs on one of Mira's replies.
CREATE TABLE local_mira_threads (
  id         TEXT PRIMARY KEY,
  title      TEXT,
  created_at TEXT NOT NULL,
  last_at    TEXT NOT NULL
);
CREATE TABLE local_mira_messages (
  id         TEXT PRIMARY KEY,
  thread_id  TEXT NOT NULL REFERENCES local_mira_threads (id) ON DELETE CASCADE,
  role       TEXT NOT NULL CHECK (role IN ('member', 'mira')),
  content    TEXT NOT NULL,
  created_at TEXT NOT NULL,
  crisis     INTEGER NOT NULL DEFAULT 0,
  signal     TEXT CHECK (signal IN ('helpful', 'unhelpful'))
);
CREATE INDEX local_mira_messages_thread ON local_mira_messages (thread_id, created_at);
