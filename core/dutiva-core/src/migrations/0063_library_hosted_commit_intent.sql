-- 63 — Commit intent for a hosted upload is durable before the first commit
-- network call. `committed` alone cannot distinguish "commit never started"
-- from "the server may have committed while its response was lost"; removal
-- sync needs that distinction to preserve tombstone cleanup evidence.
ALTER TABLE shelf_hosted_uploads
ADD COLUMN commit_started INTEGER NOT NULL DEFAULT 0 CHECK (commit_started IN (0, 1));
