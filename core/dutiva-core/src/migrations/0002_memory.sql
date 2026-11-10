-- 2 — memories (store.rs MIGRATIONS). Spec: docs/specs/memory-record.md,
-- section 8. Never edit after it ships: add migration 3 instead.
-- check_0002.py, beside this file, runs it after migration 1 and checks
-- every constraint accepts and refuses what it should; memory.rs holds the
-- same rules in Rust, tested in its own module.
--
-- The tables exist in every build; only builds with the `memory` feature
-- use them, so one database file works whatever the feature set.
--
-- The same record as the server's, plus what only a device holds:
-- the embedding, and the outbox of memory operations (spec section 6).
-- Times are RFC 3339 text, as in migration 1.

CREATE TABLE memories (
  id                   TEXT PRIMARY KEY,
  domain               TEXT NOT NULL CHECK (domain IN ('invest', 'wellness')),
  kind                 TEXT CHECK (kind IN ('fact', 'preference', 'goal', 'plan', 'philosophy', 'pattern', 'event')),
  subject_kind         TEXT,
  subject_ref          TEXT,
  text                 TEXT CHECK (text IS NULL OR length(trim(text)) BETWEEN 1 AND 4000),
  source               TEXT NOT NULL CHECK (source IN ('member_entered', 'model_proposed', 'imported')),
  provenance           TEXT NOT NULL DEFAULT '[]'
                       CHECK (json_valid(provenance) AND json_type(provenance) = 'array'),
  scope                TEXT NOT NULL CHECK (scope IN ('device_only', 'synced')),
  assistant_consent_at TEXT,
  confirmed_at         TEXT,
  review_at            TEXT,
  expires_at           TEXT,
  created_at           TEXT NOT NULL,
  -- The server's clock for this row; null while the server has not seen it,
  -- and always null for a device-only memory.
  updated_at           TEXT,
  deleted_at           TEXT,
  -- Derived on this device, never synced (spec section 2).
  embedding            BLOB,
  embedding_model      TEXT,

  -- Spec section 3, invariants 1 to 4, as on the server.
  CHECK ((deleted_at IS NULL) = (text IS NOT NULL)),
  CHECK (deleted_at IS NOT NULL OR kind IS NOT NULL),
  CHECK (deleted_at IS NOT NULL OR source <> 'member_entered' OR confirmed_at IS NOT NULL),
  CHECK (deleted_at IS NOT NULL OR confirmed_at IS NOT NULL OR source IN ('model_proposed', 'imported')),
  CHECK (confirmed_at IS NOT NULL OR assistant_consent_at IS NULL),
  CHECK ((subject_kind IS NULL) = (subject_ref IS NULL)),
  -- A device-only memory has no server clock.
  CHECK (scope = 'synced' OR updated_at IS NULL),
  -- A tombstone carries no embedding.
  CHECK (deleted_at IS NULL OR embedding IS NULL)
) STRICT;

-- The context query (spec section 5).
CREATE INDEX memories_context ON memories (updated_at DESC)
  WHERE deleted_at IS NULL AND confirmed_at IS NOT NULL AND assistant_consent_at IS NOT NULL;

-- What the member did here that the server has not confirmed yet, in order.
CREATE TABLE memory_outbox (
  seq        INTEGER PRIMARY KEY AUTOINCREMENT,
  memory_id  TEXT NOT NULL,
  op         TEXT NOT NULL CHECK (op IN ('create', 'patch', 'confirm', 'consent', 'delete')),
  -- create: every field; patch: only the fields changed; consent: {"allow": bool}.
  payload    TEXT NOT NULL DEFAULT '{}' CHECK (json_valid(payload) AND json_type(payload) = 'object'),
  created_at TEXT NOT NULL,
  state      TEXT NOT NULL DEFAULT 'pending' CHECK (state IN ('pending', 'rejected')),
  error      TEXT,
  attempts   INTEGER NOT NULL DEFAULT 0
) STRICT;

CREATE INDEX memory_outbox_by_memory ON memory_outbox (memory_id, seq);

-- The pull cursor lives in meta: memory_cursor_at and memory_cursor_id.
