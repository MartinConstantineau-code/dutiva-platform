-- 46 — whether an `own` tomb has reached the mirror. A pushed tomb can
-- expire with its remote object; one still queued cannot, or an item
-- deleted while offline would resurrect when the device came back
-- (shelf_own.rs).
ALTER TABLE shelf_own_tombs ADD COLUMN pushed INTEGER NOT NULL DEFAULT 0
  CHECK (pushed IN (0, 1));
