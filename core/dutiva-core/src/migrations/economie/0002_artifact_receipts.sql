CREATE TABLE economie_backup_receipts (
  id TEXT PRIMARY KEY,
  artifact_id TEXT NOT NULL CHECK (length(artifact_id) BETWEEN 16 AND 128),
  artifact_kind TEXT NOT NULL CHECK (artifact_kind IN ('native_backup','csv_export','kindbudget_import')),
  event_kind TEXT NOT NULL CHECK (event_kind IN ('generated','saved','shared','discarded','save_failed','restored','refused','completed')),
  operation_id TEXT REFERENCES economie_operations(operation_id),
  size_bytes INTEGER CHECK (size_bytes IS NULL OR size_bytes >= 0),
  sha256 TEXT CHECK (sha256 IS NULL OR length(sha256) = 64),
  period_start_on TEXT CHECK (period_start_on IS NULL OR period_start_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
  period_end_on TEXT CHECK (period_end_on IS NULL OR period_end_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
  error_code TEXT CHECK (error_code IS NULL OR length(error_code) BETWEEN 1 AND 64),
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms > 0),
  CHECK ((size_bytes IS NULL) = (sha256 IS NULL))
) STRICT;

CREATE INDEX economie_backup_receipts_by_artifact
  ON economie_backup_receipts (artifact_id, created_at_ms, id);
