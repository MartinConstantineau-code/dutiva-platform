-- 34 — a proposal set aside and where it came from (agent.rs; ADR-0034,
-- amended): `later_until`, while the person put it off ("Later"), it waits
-- out of sight and comes back on that day; `origin`, how it was made: a
-- look the person didn't ask for (`look`), "Look now" (`asked`), the
-- weekly look (`weekly`), or a conversation (`chat`), for "Why this?".
ALTER TABLE agent_proposals ADD COLUMN later_until TEXT;
ALTER TABLE agent_proposals ADD COLUMN origin TEXT NOT NULL DEFAULT 'look'
  CHECK (origin IN ('look', 'asked', 'weekly', 'chat'));
