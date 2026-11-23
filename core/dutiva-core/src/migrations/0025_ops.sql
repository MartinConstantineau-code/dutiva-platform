-- 25 — Dutiva Ops's records (ops.rs; ADR-0023). The member's organizations
-- as the door last read them (role, a consultant's modules, the access
-- window), and the organizations' records: one row shape for every kind
-- (the server row as JSON), with the per-row revision outbox (revision >
-- sent and no error: queued) and whether the server already holds the row
-- (`on_server`: a change to it is an update, never a second insert).
CREATE TABLE ops_memberships (
  organization_id   TEXT PRIMARY KEY,
  name              TEXT NOT NULL,
  role              TEXT NOT NULL,
  granted_modules   TEXT NOT NULL DEFAULT '[]',
  access_expires_at TEXT,
  expired           INTEGER NOT NULL DEFAULT 0
) STRICT;

CREATE TABLE ops_records (
  kind            TEXT NOT NULL,
  id              TEXT NOT NULL,
  organization_id TEXT NOT NULL,
  body            TEXT NOT NULL,
  revision        INTEGER NOT NULL DEFAULT 0,
  sent            INTEGER NOT NULL DEFAULT 0,
  error           TEXT,
  on_server       INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (kind, id)
) STRICT;

CREATE INDEX ops_records_org ON ops_records (organization_id, kind);
