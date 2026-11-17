-- 9 — a held crisis turn for Mira (Wellness): one unsent message per
-- thread, kept in the vault so an app restart loses neither the member's
-- words nor the route the turn took (ADR-0005, decision 3). mira.rs
-- writes it before a crisis send is tried and clears it when the turn
-- lands or the member removes it. It never syncs: the words reach the
-- server only when the send does.
CREATE TABLE mira_unsent (
  thread_id TEXT PRIMARY KEY,
  text      TEXT NOT NULL,
  lang      TEXT NOT NULL CHECK (lang IN ('en', 'fr')),
  self_harm INTEGER NOT NULL CHECK (self_harm IN (0, 1)),
  others    INTEGER NOT NULL CHECK (others IN (0, 1)),
  held_at   TEXT NOT NULL
) STRICT;

CREATE TABLE mira_unsent_photos (
  thread_id TEXT NOT NULL REFERENCES mira_unsent (thread_id) ON DELETE CASCADE,
  position  INTEGER NOT NULL,
  photo     BLOB NOT NULL,
  PRIMARY KEY (thread_id, position)
) STRICT;
