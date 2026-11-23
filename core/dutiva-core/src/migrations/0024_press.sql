-- 24 — Dutiva Press's desk (press.rs; ADR-0022). The member's
-- organizations as last read, and the active organization's desk: one row
-- shape for every kind (the server row as JSON), with the per-row revision
-- outbox (revision > sent and no error: queued).
CREATE TABLE press_memberships (
  organization_id TEXT PRIMARY KEY,
  name            TEXT NOT NULL,
  slug            TEXT NOT NULL,
  role            TEXT NOT NULL
) STRICT;

CREATE TABLE press_records (
  kind            TEXT NOT NULL,
  id              TEXT NOT NULL,
  organization_id TEXT NOT NULL,
  body            TEXT NOT NULL,
  revision        INTEGER NOT NULL DEFAULT 0,
  sent            INTEGER NOT NULL DEFAULT 0,
  error           TEXT,
  PRIMARY KEY (kind, id)
) STRICT;

CREATE INDEX press_records_org ON press_records (organization_id, kind);
