-- 75 — journey-consent conditional writes. Each switch carries the
-- authoritative server revision its next mutation compares against. A
-- refusal is kept separately so it is never mistaken for success.
ALTER TABLE journey_privacy ADD COLUMN server_revision INTEGER;
ALTER TABLE journey_privacy ADD COLUMN error TEXT;
