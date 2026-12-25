-- Conflicted journey-consent switches keep the authoritative server choice
-- beside the local choice until the member's resolution is explicit.
ALTER TABLE journey_privacy ADD COLUMN server_copy_read INTEGER NOT NULL DEFAULT 0
  CHECK (server_copy_read IN (0, 1));
ALTER TABLE journey_privacy ADD COLUMN server_copy_allowed INTEGER;
ALTER TABLE journey_privacy ADD COLUMN server_copy_revision INTEGER;
