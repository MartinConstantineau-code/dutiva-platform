/* 0298_advisor_execution_recovery.sql

   Durable recovery state for approved Advisor execution. `consumed` remains
   the terminal success receipt and `failed` the terminal failure receipt; the
   new `executing` state is only a claim whose effect may be incomplete.
   `consumed_at` remains the original execution timestamp, while
   `execution_lease_at` serializes recovery attempts without rewriting those
   facts. Terminal receipts may retain a null consumer after account erasure;
   only a live executing claim requires the consumer. Execution tokens are
   service-only proof that the edge, not a member
   typing a proposal id into the generic row-sync RPC, may attribute a row to
   the claimed proposal. */

begin;

alter table public.advisor_agent_proposals
  add column if not exists execution_started_at timestamptz,
  add column if not exists execution_lease_at timestamptz;

alter table public.advisor_agent_proposals
  drop constraint if exists advisor_agent_proposals_status_check;
alter table public.advisor_agent_proposals
  drop constraint if exists advisor_agent_proposals_check;
alter table public.advisor_agent_proposals
  drop constraint if exists advisor_agent_proposals_check1;
alter table public.advisor_agent_proposals
  drop constraint if exists advisor_agent_proposals_execution_time;

alter table public.advisor_agent_proposals
  add constraint advisor_agent_proposals_status_check
  check (status in ('pending','executing','consumed','failed','withdrawn'));
alter table public.advisor_agent_proposals
  add constraint advisor_agent_proposals_execution_actor_check
  check ((status in ('executing','consumed','failed')) = (consumed_at is not null));
alter table public.advisor_agent_proposals
  add constraint advisor_agent_proposals_execution_user_check
  check (status <> 'executing' or consumed_by_user_id is not null);
alter table public.advisor_agent_proposals
  add constraint advisor_agent_proposals_executing_start_check
  check (status <> 'executing' or execution_started_at is not null);
alter table public.advisor_agent_proposals
  add constraint advisor_agent_proposals_execution_lease_check
  check (execution_lease_at is null or execution_started_at is not null);

create table if not exists public.advisor_agent_execution_tokens (
  proposal_id uuid primary key references public.advisor_agent_proposals(id) on delete cascade,
  organization_id uuid not null references public.organizations(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  token uuid not null default gen_random_uuid(),
  created_at timestamptz not null default now()
);

alter table public.advisor_agent_execution_tokens enable row level security;
revoke all on public.advisor_agent_execution_tokens from public, anon, authenticated;
grant all on public.advisor_agent_execution_tokens to service_role;

comment on table public.advisor_agent_execution_tokens is
  'Service-only execution proof for one claimed Advisor proposal. Members never read or write these tokens.';

comment on column public.advisor_agent_proposals.execution_lease_at is
  'Compare-updated on every recovery attempt; consumed_at stays the original execution timestamp.';

commit;
