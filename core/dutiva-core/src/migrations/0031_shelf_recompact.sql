-- 31 — shelf@2's recompaction (ADR-0029, step 4; shelf.rs): whether a
-- chunk has been through it (rewritten harder, or found not worth it), so
-- each is tried once. A chunk's id doesn't change; its sealed length does.
ALTER TABLE shelf_chunks ADD COLUMN packed INTEGER NOT NULL DEFAULT 0
  CHECK (packed IN (0, 1));
