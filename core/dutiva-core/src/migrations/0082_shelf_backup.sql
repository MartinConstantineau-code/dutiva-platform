-- Durable object-only Library backup jobs (shelf_backup.rs).
-- The job rows let an interrupted publication resume exactly; the vault blob
-- is the scrubbed encrypted snapshot captured before the job began, not a
-- live database file copy.
CREATE TABLE shelf_backup_jobs (
  id         TEXT PRIMARY KEY,
  one        INTEGER NOT NULL DEFAULT 1 CHECK (one = 1) UNIQUE,
  created_at TEXT NOT NULL,
  site       TEXT NOT NULL,
  vault      BLOB NOT NULL CHECK (length(vault) > 0),
  files      TEXT NOT NULL CHECK (length(files) > 0),
  manifest   BLOB
) STRICT;

CREATE TABLE shelf_backup_parts (
  job_id     TEXT NOT NULL REFERENCES shelf_backup_jobs(id) ON DELETE CASCADE,
  kind       TEXT NOT NULL CHECK (kind IN ('vault', 'file')),
  name       TEXT NOT NULL,
  part_index INTEGER NOT NULL CHECK (part_index >= 0),
  part_count INTEGER NOT NULL CHECK (part_count > 0 AND part_index < part_count),
  len        INTEGER NOT NULL CHECK (len BETWEEN 1 AND 8388608),
  blake3     TEXT NOT NULL CHECK (length(blake3) = 64),
  PRIMARY KEY (job_id, kind, name, part_index)
) STRICT;

CREATE INDEX shelf_backup_parts_by_job
  ON shelf_backup_parts (job_id, kind, name, part_index);
