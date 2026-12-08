-- 0038 — idea suggestions (dutiva-platform ADR-0036): Tally's weekly ideas
-- land as review cards; accepting one watches the symbol and starts its
-- unscanned thesis draft. Themes have holder-editable rows, with the
-- engine's defaults used only when the holder has none yet.

begin;

alter table public.agent_suggestions drop constraint agent_suggestions_kind_check;
alter table public.agent_suggestions
  add constraint agent_suggestions_kind_check
  check (
    kind in (
      'strategy', 'rule_add', 'scope_add', 'rule_tune', 'thesis', 'goal', 'scan',
      'swot', 'profile', 'memory', 'recurring', 'stress_scenario', 'order_cross',
      'exit_proposal', 'extraction', 'watchlist', 'cash', 'order', 'charter_clause',
      'idea'
    )
  );

create table if not exists public.invest_idea_themes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  theme text not null check (char_length(theme) between 2 and 80),
  enabled boolean not null default true,
  created_at timestamptz not null default now(),
  unique (user_id, theme)
);

drop policy if exists agent_suggestions_self on public.agent_suggestions;
create policy agent_suggestions_self on public.agent_suggestions
  for all to authenticated
  using (
    user_id = (select auth.uid())
    and (select public.invest_has_access())
    and (kind <> 'idea' or (select public.invest_is_internal()))
  )
  with check (
    user_id = (select auth.uid())
    and (select public.invest_has_access())
    and (kind <> 'idea' or (select public.invest_is_internal()))
  );

alter table public.invest_idea_themes enable row level security;
create policy invest_idea_themes_self on public.invest_idea_themes
  for all to authenticated
  using (
    user_id = (select auth.uid())
    and (select public.invest_has_access())
    and (select public.invest_is_internal())
  )
  with check (
    user_id = (select auth.uid())
    and (select public.invest_has_access())
    and (select public.invest_is_internal())
  );
revoke all on public.invest_idea_themes from anon;

commit;
