-- 0007_retire_warning_suggestions.sql
--
-- Repair: engine warning cards filed with machine titles —
-- "Missing no_mark for undefined", "Missing fx_missing for cash:CAD" —
-- raw warning codes plus a detail that is null for every symbol-keyed
-- warning. buildCandidates now files human bilingual titles, and healed
-- warnings expire through deadPremiseKeys; this migration retires the
-- unreadable rows already queued so the next sweep refiles cleanly.
-- Dismissed, not deleted — status is reversible and the audit trail survives.

update public.agent_suggestions
set status = 'dismissed',
    resolved_at = coalesce(resolved_at, now())
where status = 'pending'
  and kind = 'profile'
  and title ~ '^Missing [a-z_]+ ';
