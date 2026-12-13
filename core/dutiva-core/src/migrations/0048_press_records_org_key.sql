-- 48 — Press records are organization-scoped even when their id is not a
-- server UUID. Paige's legacy default conversation is `default` in every
-- organization, so `(kind, id)` could not hold one in each without one
-- overwriting the other.
CREATE TABLE press_records_org_key (
  kind            TEXT NOT NULL,
  id              TEXT NOT NULL,
  organization_id TEXT NOT NULL,
  body            TEXT NOT NULL,
  revision        INTEGER NOT NULL DEFAULT 0,
  sent            INTEGER NOT NULL DEFAULT 0,
  error           TEXT,
  PRIMARY KEY (kind, organization_id, id)
) STRICT;

INSERT INTO press_records_org_key
  (kind, id, organization_id, body, revision, sent, error)
SELECT kind, id, organization_id, body, revision, sent, error
  FROM press_records;

DROP TABLE press_records;
ALTER TABLE press_records_org_key RENAME TO press_records;
CREATE INDEX press_records_org ON press_records (organization_id, kind);
