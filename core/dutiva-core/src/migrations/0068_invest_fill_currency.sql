-- 68 — Invest order fills keep the execution-time quote currency the server
-- preserved. Existing device rows stay NULL: their currency was never stored
-- and must not be invented.
ALTER TABLE order_fills ADD COLUMN currency TEXT;
