-- 16 — check-ups as the device last read them (checkups.rs; Invest):
-- each holding's reason and business checks, their answers, goals,
-- topics, alerts not dismissed, the holder's alert rules and their runs.
-- A copy of the server's rows, replaced whole on every sync and wiped on
-- sign-out. Verdicts (status, observed) are the server's, kept only as
-- the server gave them. JSON is kept as text, as sent.
CREATE TABLE checkups (
  id                TEXT PRIMARY KEY,
  asset_class       TEXT NOT NULL,
  symbol            TEXT NOT NULL,
  thesis            TEXT NOT NULL,
  thesis_fr         TEXT,
  intent            TEXT NOT NULL,
  checks            TEXT NOT NULL,
  status            TEXT NOT NULL,
  eval_detail       TEXT,
  last_evaluated_at TEXT,
  reaffirmed_at     TEXT,
  broken_since      TEXT,
  next_review       TEXT,
  seq               INTEGER NOT NULL
) STRICT;
CREATE TABLE check_answers (
  id         TEXT PRIMARY KEY,
  thesis_id  TEXT NOT NULL,
  check_id   TEXT NOT NULL,
  answer     TEXT NOT NULL,
  created_at TEXT NOT NULL
) STRICT;
CREATE INDEX check_answers_by_check ON check_answers (thesis_id, check_id, created_at);
CREATE TABLE goals (
  id                TEXT PRIMARY KEY,
  title             TEXT NOT NULL,
  metric            TEXT NOT NULL,
  op                TEXT NOT NULL,
  target            TEXT NOT NULL,
  deadline          TEXT,
  status            TEXT NOT NULL,
  observed          TEXT,
  last_evaluated_at TEXT,
  seq               INTEGER NOT NULL
) STRICT;
CREATE TABLE topics (
  id               TEXT PRIMARY KEY,
  theme            TEXT NOT NULL,
  direction        TEXT NOT NULL,
  symbols          TEXT NOT NULL,
  note             TEXT,
  last_reviewed_at TEXT,
  seq              INTEGER NOT NULL
) STRICT;
CREATE TABLE alerts (
  id         TEXT PRIMARY KEY,
  symbol     TEXT,
  title      TEXT NOT NULL,
  body       TEXT,
  title_fr   TEXT,
  body_fr    TEXT,
  status     TEXT NOT NULL,
  created_at TEXT NOT NULL
) STRICT;
CREATE TABLE alert_rules (
  id      TEXT PRIMARY KEY,
  name    TEXT NOT NULL,
  enabled INTEGER NOT NULL,
  cadence TEXT NOT NULL,
  seq     INTEGER NOT NULL
) STRICT;
CREATE TABLE rule_runs (
  id          TEXT PRIMARY KEY,
  strategy_id TEXT,
  status      TEXT NOT NULL,
  created_at  TEXT NOT NULL
) STRICT;
