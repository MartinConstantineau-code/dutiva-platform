-- How far an organization lets its members' assistants go (ADR-0034,
-- the organization's ceiling). A map from a kind of action to the most it
-- may do: {"record": "off", "send": "suggest"}. A kind not listed keeps
-- its own ceiling; every member's device applies the lowest of the
-- person's choice, the kind's ceiling and this. Admins set it, through
-- the existing "Org admins can update organizations" policy.

create or replace function public.agent_ceiling_valid(c jsonb)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select jsonb_typeof(c) = 'object'
     and not exists (
       select 1
       from jsonb_each(c) as e(kind, level)
       where e.kind not in ('read', 'organize', 'remind', 'draft',
                            'record', 'send', 'money', 'verdict')
          or jsonb_typeof(e.level) <> 'string'
          or (e.level #>> '{}') not in ('off', 'suggest', 'prepare', 'act')
     );
$$;

revoke execute on function public.agent_ceiling_valid(jsonb) from public, anon;
grant execute on function public.agent_ceiling_valid(jsonb) to authenticated, service_role;

alter table public.organizations
  add column if not exists agent_ceiling jsonb not null default '{}'::jsonb;

alter table public.organizations
  drop constraint if exists organizations_agent_ceiling_valid;
alter table public.organizations
  add constraint organizations_agent_ceiling_valid
  check (public.agent_ceiling_valid(agent_ceiling));

comment on column public.organizations.agent_ceiling is
  'How far members'' assistants may go, by kind of action (ADR-0034). Set by admins.';

-- Admins set only this column directly; the other organization settings keep
-- their existing paths.
grant update (agent_ceiling) on public.organizations to authenticated;
