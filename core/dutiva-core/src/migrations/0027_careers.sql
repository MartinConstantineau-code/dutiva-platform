-- 27 — Dutiva Careers (careers.rs; ADR-0026): a candidate's own records
-- (their profile and applications) and the public job board as last
-- read, one row shape for every kind (the server row as JSON), with the
-- per-row revision outbox (revision > sent and no error: queued).
CREATE TABLE careers_records (
  kind     TEXT NOT NULL,
  id       TEXT NOT NULL,
  body     TEXT NOT NULL,
  revision INTEGER NOT NULL DEFAULT 0,
  sent     INTEGER NOT NULL DEFAULT 0,
  error    TEXT,
  PRIMARY KEY (kind, id)
) STRICT;
