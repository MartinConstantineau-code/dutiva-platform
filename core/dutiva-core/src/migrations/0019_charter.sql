-- 19 — the Charter as the device last read it (charter.rs; Invest): every
-- version with the server's read of it, and the decision log. A copy of
-- the server's rows, replaced whole on every sync and wiped on sign-out;
-- nothing here is written by the holder on the device.
CREATE TABLE charters (
  id                TEXT PRIMARY KEY,
  version           INTEGER NOT NULL,
  status            TEXT NOT NULL,
  body              TEXT NOT NULL,
  change_reason     TEXT,
  signed_at         TEXT,
  signed_name       TEXT,
  stress_edit       INTEGER NOT NULL,
  effective_at      TEXT,
  confirmed_at      TEXT,
  eval_state        TEXT,
  eval_detail       TEXT,
  last_evaluated_at TEXT
) STRICT;
CREATE TABLE decisions (
  id           TEXT PRIMARY KEY,
  kind         TEXT NOT NULL,
  what         TEXT NOT NULL,
  why          TEXT NOT NULL,
  expected     TEXT,
  check_at     TEXT,
  outcome      TEXT,
  outcome_note TEXT,
  created_at   TEXT NOT NULL
) STRICT;
