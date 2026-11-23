-- Dutiva Sentinel's estate (sentinel.rs; ADR-0024). The member's
-- organizations as last read, and the active organization's estate: one row
-- shape for every kind (the server row as JSON), with the per-row revision
-- outbox (revision > sent and no error: queued). A control's state is kept
-- by its control's id; every other row by its own; the shared feed and
-- catalogue are kept once per organization.
CREATE TABLE sentinel_memberships (
  organization_id       TEXT PRIMARY KEY,
  name                  TEXT NOT NULL,
  role                  TEXT NOT NULL,
  scan_max_tier         INTEGER NOT NULL DEFAULT 1,
  deletion_requested_at TEXT
) STRICT;

CREATE TABLE sentinel_records (
  kind            TEXT NOT NULL,
  id              TEXT NOT NULL,
  organization_id TEXT NOT NULL,
  body            TEXT NOT NULL,
  revision        INTEGER NOT NULL DEFAULT 0,
  sent            INTEGER NOT NULL DEFAULT 0,
  error           TEXT,
  PRIMARY KEY (kind, organization_id, id)
) STRICT;
