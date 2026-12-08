/* 0265_advisor_agent_proposal_authorization.sql

   Server authority for assistant-driven organization mutations
   (dutiva-platform ADR-0034 and the round-12 organization-action contract).
   A proposal the Advisor may execute is no longer only a client-side card:
   the server binds its originating organization and actor, exact action,
   payload digest, observed authority revision and expiry. Execution claims
   the still-pending row once, then writes through the approving member's own
   JWT/RLS. The consumed row is the idempotent receipt; replaying it cannot
   execute the payload again. */

create table if not exists public.advisor_agent_proposals (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  conversation_id uuid references public.conversations(id) on delete set null,
  requested_by_user_id uuid not null references auth.users(id) on delete cascade,
  tool_id text not null check (tool_id in (
    'tasks.create', 'tasks.complete',
    'communications.log', 'communications.mark_sent',
    'documents.approve', 'documents.send_for_signature'
  )),
  action_kind text not null check (action_kind in ('read', 'organize', 'remind', 'draft',
    'record', 'send', 'money', 'verdict')),
  payload jsonb not null default '{}'::jsonb check (jsonb_typeof(payload) = 'object'),
  payload_digest text not null check (payload_digest ~ '^[0-9a-f]{64}$'),
  authorization_revision text not null check (authorization_revision ~ '^[0-9a-f]{64}$'),
  status text not null default 'pending' check (status in ('pending','consumed','failed','withdrawn')),
  expires_at timestamptz not null default (now() + interval '7 days'),
  result_entity_id uuid,
  result_detail jsonb not null default '{}'::jsonb check (jsonb_typeof(result_detail) = 'object'),
  error_code text check (error_code is null or error_code ~ '^[a-z_]+$'),
  created_at timestamptz not null default now(),
  consumed_at timestamptz,
  consumed_by_user_id uuid references auth.users(id) on delete set null,
  check ((status in ('consumed','failed')) = (consumed_at is not null)),
  check ((status in ('consumed','failed')) = (consumed_by_user_id is not null))
);

create unique index if not exists advisor_agent_proposals_pending_identity_uniq
  on public.advisor_agent_proposals (organization_id, payload_digest)
  where status = 'pending';

create index if not exists advisor_agent_proposals_org_status_idx
  on public.advisor_agent_proposals (organization_id, status, created_at desc);
create index if not exists advisor_agent_proposals_user_idx
  on public.advisor_agent_proposals (requested_by_user_id, created_at desc);

comment on table public.advisor_agent_proposals is
  'Server-bound Advisor action proposals. A consumed row is the one-use execution receipt.';
comment on column public.advisor_agent_proposals.payload_digest is
  'SHA-256 of canonical organization, actor, tool, action kind and exact action params.';
comment on column public.advisor_agent_proposals.authorization_revision is
  'SHA-256 of the role, module scope, access expiry and organization ceiling observed when filed.';

-- Records an assistant creates carry their one-use proposal receipt. Manual
-- writes leave it null, preserving the distinction between a person's own
-- domain operation and an assistant-driven mutation.
alter table public.compliance_tasks
  add column if not exists agent_proposal_id uuid references public.advisor_agent_proposals(id) on delete set null;
alter table public.hr_communications
  add column if not exists agent_proposal_id uuid references public.advisor_agent_proposals(id) on delete set null;
alter table public.hr_document_audit_events
  add column if not exists agent_proposal_id uuid references public.advisor_agent_proposals(id) on delete set null;
create index if not exists compliance_tasks_agent_proposal_idx
  on public.compliance_tasks(agent_proposal_id) where agent_proposal_id is not null;
create index if not exists hr_communications_agent_proposal_idx
  on public.hr_communications(agent_proposal_id) where agent_proposal_id is not null;
create index if not exists hr_document_audit_events_agent_proposal_idx
  on public.hr_document_audit_events(agent_proposal_id) where agent_proposal_id is not null;

alter table public.advisor_agent_proposals enable row level security;

-- Members may inspect their organization's proposal/receipt list. Only the
-- service role files, consumes or withdraws rows; there is deliberately no
-- client write policy.
create policy "Members read advisor action proposals"
  on public.advisor_agent_proposals for select to authenticated
  using (public.is_org_member(organization_id, (select auth.uid())));

revoke all on public.advisor_agent_proposals from anon, authenticated;
grant select on public.advisor_agent_proposals to authenticated;
grant all on public.advisor_agent_proposals to service_role;

-- `off` withdraws pending proposals of that kind. The trigger is definer-owned
-- so an admin's ceiling update can settle rows members may only read; it writes
-- no content anywhere else.
create or replace function public.advisor_withdraw_ceiling_off()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  k text;
begin
  for k in
    select e.key
      from jsonb_each_text(new.agent_ceiling) as e(key, level)
     where e.level = 'off'
       and coalesce(old.agent_ceiling ->> e.key, 'act') <> 'off'
  loop
    update public.advisor_agent_proposals
       set status = 'withdrawn'
     where organization_id = new.id
       and status = 'pending'
       and action_kind = k;
  end loop;
  return new;
end;
$$;

revoke execute on function public.advisor_withdraw_ceiling_off() from public, anon, authenticated;

drop trigger if exists organizations_withdraw_advisor_ceiling_off on public.organizations;
create trigger organizations_withdraw_advisor_ceiling_off
  after update of agent_ceiling on public.organizations
  for each row
  when (old.agent_ceiling is distinct from new.agent_ceiling)
  execute function public.advisor_withdraw_ceiling_off();


-- Membership revocation withdraws that member's pending proposals at the
-- server. Role reduction and ceiling reduction do not need a row rewrite:
-- execution rereads both freshly before the one-use claim. Time-only
-- consultant expiry is enforced the same way at execution.
create or replace function public.advisor_withdraw_member_departed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if TG_OP = 'DELETE' then
    update public.advisor_agent_proposals
       set status = 'withdrawn'
     where organization_id = old.organization_id
       and requested_by_user_id = old.user_id
       and status = 'pending';
    return old;
  end if;
  if new.status <> 'active' then
    update public.advisor_agent_proposals
       set status = 'withdrawn'
     where organization_id = new.organization_id
       and requested_by_user_id = new.user_id
       and status = 'pending';
  end if;
  return new;
end;
$$;

revoke execute on function public.advisor_withdraw_member_departed() from public, anon, authenticated;

drop trigger if exists organization_members_withdraw_advisor_status on public.organization_members;
create trigger organization_members_withdraw_advisor_status
  after update of status on public.organization_members
  for each row
  when (old.status is distinct from new.status)
  execute function public.advisor_withdraw_member_departed();

drop trigger if exists organization_members_withdraw_advisor_delete on public.organization_members;
create trigger organization_members_withdraw_advisor_delete
  after delete on public.organization_members
  for each row
  execute function public.advisor_withdraw_member_departed();
