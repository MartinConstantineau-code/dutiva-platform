-- 21 — Dutiva HR's workspace (hr_work.rs; HR, ADR-0020). The member's
-- organizations as last read, and the active organization's records the
-- member may read: one row shape for every kind (the server row as JSON),
-- with the per-row revision outbox (revision > sent and no error: queued).
CREATE TABLE hr_memberships (
  organization_id   TEXT PRIMARY KEY,
  organization_name TEXT NOT NULL,
  role              TEXT NOT NULL,
  granted_modules   TEXT NOT NULL DEFAULT '[]',
  access_expires_at TEXT
) STRICT;

CREATE TABLE hr_records (
  kind            TEXT NOT NULL,
  id              TEXT NOT NULL,
  organization_id TEXT NOT NULL,
  body            TEXT NOT NULL,
  revision        INTEGER NOT NULL DEFAULT 0,
  sent            INTEGER NOT NULL DEFAULT 0,
  error           TEXT,
  PRIMARY KEY (kind, id)
) STRICT;

CREATE INDEX hr_records_org ON hr_records (organization_id, kind);
