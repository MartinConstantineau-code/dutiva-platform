-- 33 — how much the assistant may do (agent.rs; ADR-0034): what it
-- proposes, and what became of each proposal. The person's level and the
-- kinds of action allowed to run on their own are meta values. A proposal
-- holds what applying it does (`payload`), what it is about (`subject`,
-- the ids it touches; `args`, the names the app words it with), where it
-- came from (`sources`) and, once done, how to take it back (`undo`).
-- Decided proposals are the log ("What [assistant] did").
CREATE TABLE agent_proposals (
  id         TEXT PRIMARY KEY,
  kind       TEXT NOT NULL CHECK (kind IN
               ('read', 'organize', 'remind', 'draft', 'record', 'send', 'money', 'verdict')),
  action     TEXT NOT NULL,
  dedupe     TEXT NOT NULL,
  subject    TEXT NOT NULL DEFAULT '[]',
  args       TEXT NOT NULL DEFAULT '[]',
  payload    TEXT NOT NULL DEFAULT '{}',
  sources    TEXT NOT NULL DEFAULT '[]',
  state      TEXT NOT NULL CHECK (state IN
               ('pending', 'done', 'declined', 'expired', 'withdrawn', 'undone', 'failed')),
  decided_by TEXT CHECK (decided_by IN ('person', 'rule')),
  undo       TEXT,
  error      TEXT,
  created_at TEXT NOT NULL,
  expires_at TEXT NOT NULL,
  decided_at TEXT
) STRICT;

CREATE INDEX agent_proposals_state ON agent_proposals (state, created_at);
CREATE INDEX agent_proposals_dedupe ON agent_proposals (dedupe);
