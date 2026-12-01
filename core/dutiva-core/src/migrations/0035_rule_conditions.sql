-- 35 — an alert rule's conditions and what it watches, so the holder can
-- change them on the device (checkups.rs). Filled on the next sync.
ALTER TABLE alert_rules ADD COLUMN rules TEXT NOT NULL DEFAULT '[]';
ALTER TABLE alert_rules ADD COLUMN scope TEXT NOT NULL DEFAULT '{}';
