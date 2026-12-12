-- 43 — the journey switches sync (Wellness). They are consent state:
-- every device has to agree about what Mira may read, and the server
-- needs the same state to keep closed parts out of her context. A row
-- the member changed locally waits dirty until sync carries the whole
-- four-switch state; rows written before this migration are dirty too,
-- so an upgrade does not silently keep a closed switch server-open.
ALTER TABLE journey_privacy ADD COLUMN synced INTEGER NOT NULL DEFAULT 0 CHECK (synced IN (0, 1));
