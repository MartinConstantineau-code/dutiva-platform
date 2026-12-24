-- 64 — Hosted object deletion is asynchronous after the item tombstone is
-- admitted. `object_cleanup_done` is local durable evidence that the storage
-- edge reported no captured cleanup rows left for the item; until then every
-- serialized hosted pass retries the exact item-scoped cleanup call.
ALTER TABLE shelf_hosted_items
ADD COLUMN object_cleanup_done INTEGER NOT NULL DEFAULT 0 CHECK (object_cleanup_done IN (0, 1));
