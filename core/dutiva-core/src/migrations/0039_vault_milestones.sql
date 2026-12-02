-- 39 — milestones the member marked in Story, in the vault on the
-- device (moments.rs, ADR-0009 decision 3). A milestone is the member's
-- own words and the day they chose; it leaves the device only when they
-- share it as a post themselves.

CREATE TABLE vault_milestones (
  id             TEXT PRIMARY KEY,
  text           TEXT NOT NULL,
  day            TEXT NOT NULL,
  created_at     TEXT NOT NULL,
  shared_post_id TEXT
) STRICT;
