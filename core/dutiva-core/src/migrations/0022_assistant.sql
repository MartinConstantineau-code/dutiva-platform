-- 22 — one assistant on this device (assistant.rs; ADR-0018 amended
-- 2026-11-22): Mira's (13) and Tally's (20) conversations with a device
-- model or the person's own move into one pair of tables, and the
-- stored choices take the shared names. A vault holds one product's, so
-- at most one of the two old pairs has rows.
--
-- `role` is `user` (the person) or `assistant`; `crisis` marks the fixed
-- reply to a crisis turn; `signal` is the person's thumbs on a reply;
-- `proposals` a reply's proposals as JSON (`[{kind, value, state}]`).
CREATE TABLE assistant_threads (
  id         TEXT PRIMARY KEY,
  title      TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
) STRICT;
CREATE TABLE assistant_messages (
  id         TEXT PRIMARY KEY,
  thread_id  TEXT NOT NULL,
  role       TEXT NOT NULL CHECK (role IN ('user', 'assistant')),
  content    TEXT NOT NULL,
  created_at TEXT NOT NULL,
  crisis     INTEGER NOT NULL DEFAULT 0,
  signal     TEXT CHECK (signal IN ('helpful', 'unhelpful')),
  proposals  TEXT
) STRICT;
CREATE INDEX assistant_messages_thread ON assistant_messages (thread_id, created_at);

INSERT INTO assistant_threads (id, title, created_at, updated_at)
  SELECT id, title, created_at, last_at FROM local_mira_threads;
INSERT INTO assistant_messages (id, thread_id, role, content, created_at, crisis, signal)
  SELECT id, thread_id, CASE role WHEN 'member' THEN 'user' ELSE 'assistant' END,
         content, created_at, crisis, signal
  FROM local_mira_messages;
INSERT INTO assistant_threads (id, title, created_at, updated_at)
  SELECT id, nullif(title, ''), updated_at, updated_at FROM tally_local_threads;
INSERT INTO assistant_messages (id, thread_id, role, content, created_at, proposals)
  SELECT id, thread_id, CASE role WHEN 'user' THEN 'user' ELSE 'assistant' END,
         content, created_at, proposals
  FROM tally_local_messages;
DROP TABLE local_mira_messages;
DROP TABLE local_mira_threads;
DROP TABLE tally_local_messages;
DROP TABLE tally_local_threads;

-- Where the assistant thinks. Wellness's `local` was the member's own
-- model, or the phone's model behind its server (ADR-0016's
-- `gemma-4-e2b` at 127.0.0.1), which is now a model on this device with
-- no server: that one becomes `device` and its address is forgotten.
UPDATE meta SET value = 'device'
  WHERE key = 'mira_brain' AND value = 'local'
    AND EXISTS (SELECT 1 FROM meta WHERE key = 'local_model_name' AND value = 'gemma-4-e2b')
    AND EXISTS (SELECT 1 FROM meta WHERE key = 'local_model_url'
                  AND value LIKE 'http://127.0.0.1:%');
DELETE FROM meta
  WHERE key IN ('local_model_url', 'local_model_name', 'local_model_token')
    AND EXISTS (SELECT 1 FROM meta WHERE key = 'mira_brain' AND value = 'device');
UPDATE meta SET value = 'own' WHERE key = 'mira_brain' AND value = 'local';
UPDATE meta SET key = 'assistant_brain' WHERE key IN ('mira_brain', 'tally_brain');
UPDATE meta SET key = 'own_model_url' WHERE key IN ('local_model_url', 'tally_own_url');
UPDATE meta SET key = 'own_model_name' WHERE key IN ('local_model_name', 'tally_own_model');
UPDATE meta SET key = 'own_model_key' WHERE key IN ('local_model_token', 'tally_own_key');
-- Mira kept a bare server address; every address is now the API's base,
-- where `/v1` is added to one without a path (assistant.rs, `chat_base`).
UPDATE meta SET value = value || '/v1'
  WHERE key = 'own_model_url' AND substr(value, instr(value, '://') + 3) NOT LIKE '%/%';
