-- 7 — "In my provider notes" on a field-guide line (guide.rs), as the
-- server's portal_guide_lines has it (provider_include). Only s9, s5 and s8
-- lines carry it; the core keeps that rule.
ALTER TABLE guide_lines ADD COLUMN provider_include INTEGER NOT NULL DEFAULT 0
  CHECK (provider_include IN (0, 1));
