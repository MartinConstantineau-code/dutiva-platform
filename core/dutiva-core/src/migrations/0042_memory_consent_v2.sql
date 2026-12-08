-- 42 — versioned memory consent state and durable operation identities.
-- Legacy positive operations cannot be rebased into the versioned protocol:
-- keep their content locally, hold them for reconciliation, and require a
-- fresh explicit member choice. Privacy-reducing operations remain safe to
-- send because they need no positive authorization version.

ALTER TABLE memories ADD COLUMN consent_revision INTEGER NOT NULL DEFAULT 0
  CHECK (consent_revision >= 0);
ALTER TABLE memories ADD COLUMN change_seq INTEGER NOT NULL DEFAULT 0
  CHECK (change_seq >= 0);

CREATE TABLE memory_outbox_v2 (
  seq INTEGER PRIMARY KEY AUTOINCREMENT,
  memory_id TEXT NOT NULL,
  op TEXT NOT NULL CHECK (op IN ('create', 'patch', 'confirm', 'consent', 'delete', 'revoke_all')),
  payload TEXT NOT NULL DEFAULT '{}' CHECK (json_type(payload) = 'object'),
  created_at TEXT NOT NULL,
  state TEXT NOT NULL DEFAULT 'pending' CHECK (state IN ('pending', 'rejected', 'held')),
  error TEXT,
  attempts INTEGER NOT NULL DEFAULT 0,
  operation_id TEXT NOT NULL UNIQUE,
  expected_epoch INTEGER CHECK (expected_epoch IS NULL OR expected_epoch >= 0),
  expected_revision INTEGER CHECK (expected_revision IS NULL OR expected_revision >= 0)
) STRICT;

INSERT INTO memory_outbox_v2 (
  seq, memory_id, op, payload, created_at, state, error, attempts,
  operation_id, expected_epoch, expected_revision
)
SELECT
  seq,
  memory_id,
  op,
  payload,
  created_at,
  CASE
    WHEN state = 'pending' AND (
      op = 'delete' OR (op = 'consent' AND json_type(payload, '$.allow') = 'false')
    ) THEN 'pending'
    WHEN state = 'pending' THEN 'held'
    ELSE state
  END,
  error,
  attempts,
  printf('%s-%s-%s-%s-%s',
    hex(randomblob(4)), hex(randomblob(2)), hex(randomblob(2)),
    hex(randomblob(2)), hex(randomblob(6))),
  NULL,
  NULL
FROM memory_outbox;

DROP TABLE memory_outbox;
ALTER TABLE memory_outbox_v2 RENAME TO memory_outbox;

CREATE INDEX memory_outbox_state_seq ON memory_outbox(state, seq);
CREATE INDEX memory_outbox_memory_state ON memory_outbox(memory_id, state);
