-- 38 — the member's topics, in the vault on the device (topics.rs,
-- ADR-0009 decision 2). They are never sent: no outbox, no sync. The
-- fixed list itself lives on the server (community_topics); what the
-- member picks — and what they are not interested in — stays here.

CREATE TABLE vault_topics (
  topic_key  TEXT PRIMARY KEY,
  source     TEXT NOT NULL CHECK (source IN ('member', 'mira')),
  created_at TEXT NOT NULL
) STRICT;

CREATE TABLE vault_topic_blocks (
  topic_key  TEXT PRIMARY KEY,
  created_at TEXT NOT NULL
) STRICT;
