-- 0029 — charter_clause joins agent_suggestions (CHARTER.md §5, build
-- step 6). A drafted clause waits in the review inbox like every other
-- Tally artifact; the server-side accept path is the only way it can
-- touch the holder's draft — never a signed version, never the status,
-- never a lint override.

alter table public.agent_suggestions drop constraint agent_suggestions_kind_check;

alter table public.agent_suggestions
  add constraint agent_suggestions_kind_check
  check (
    kind in (
      'strategy',
      'rule_add',
      'scope_add',
      'rule_tune',
      'thesis',
      'goal',
      'scan',
      'swot',
      'profile',
      'memory',
      'recurring',
      'stress_scenario',
      'order_cross',
      'exit_proposal',
      'extraction',
      'watchlist',
      'cash',
      'order',
      'charter_clause'
    )
  );
