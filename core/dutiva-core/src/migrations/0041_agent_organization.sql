-- 41 — immutable local originating organization for organization proposals.
-- Old proposals cannot be safely attributed to the current workspace;
-- leave them unbound and refuse their effects rather than guessing.
ALTER TABLE agent_proposals ADD COLUMN organization_id TEXT;
