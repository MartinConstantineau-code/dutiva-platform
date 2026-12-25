-- Durable approval-attempt markers. Once application starts, a nonterminal
-- failure means the outcome is uncertain; automatic withdrawal/expiry must
-- not hide that row before explicit recovery or withdrawal.
ALTER TABLE agent_proposals ADD COLUMN apply_attempted_at TEXT;
