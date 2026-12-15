/* 0017_helm_execution_recovery — durable identity for assistant execution.

   A confirmed proposal is the execution claim. Its execution id is minted once
   with the proposal, before confirmation, so a retry after a lost response uses
   the same database operation and the same created row/run instead of minting a
   second effect. `execution_lease_at` serializes recovery attempts without
   moving `decided_at`, which remains the execution timestamp for stable facts.
   The workflow RPC accepts that server-generated run id only for a confirmed
   proposal; the proposal executor still decides whether a recovered row is the
   same operation. */

begin;

alter table public.helm_proposals
  add column if not exists execution_id uuid;

update public.helm_proposals
   set execution_id = gen_random_uuid()
 where execution_id is null;

alter table public.helm_proposals
  alter column execution_id set not null;

alter table public.helm_proposals
  alter column execution_id set default gen_random_uuid();

alter table public.helm_proposals
  add column if not exists execution_lease_at timestamptz;

update public.helm_proposals
   set execution_lease_at = decided_at
 where status = 'confirmed'
   and execution_lease_at is null;

create unique index if not exists helm_proposals_execution_id_uniq
  on public.helm_proposals (execution_id);

comment on column public.helm_proposals.execution_id is
  'Server-generated identity reused as the row-sync operation id and as the id of the single row or workflow run created by the proposal.';

create or replace function ops_private.ops_start_workflow(
  p_workflow uuid,
  p_subject_type text,
  p_subject_id uuid,
  p_run_id uuid
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_wf record;
  v_run uuid;
  v_step jsonb;
  v_exists boolean;
  v_reach boolean;
  v_links jsonb := '[]'::jsonb;
begin
  select id, organization_id, steps, active into v_wf from public.workflows where id = p_workflow;
  if v_wf.id is null or not public.can_reach_module(v_wf.organization_id, 'work') then
    return jsonb_build_object('error', 'not_found');
  end if;
  if not public.can_write_module(v_wf.organization_id, 'work') then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  if not v_wf.active then
    return jsonb_build_object('error', 'workflow_paused');
  end if;
  if jsonb_array_length(v_wf.steps) = 0 then
    return jsonb_build_object('error', 'no_steps');
  end if;
  if (p_subject_type is null) <> (p_subject_id is null) then
    return jsonb_build_object('error', 'bad_subject');
  end if;
  if p_subject_type is not null then
    if p_subject_type not in (
      'crm_companies','crm_contacts','crm_opportunities','comms_log','tasks','plans','workflows',
      'approvals','knowledge_entries','finance_entities','finance_parties','finance_accounts',
      'finance_deals','finance_commitments','finance_capital_calls','finance_holdings',
      'finance_decisions','gov_records','gov_decisions','gov_officers','gov_shareholders','gov_filings') then
      return jsonb_build_object('error', 'bad_subject');
    end if;
    v_reach := case
      when p_subject_type in ('finance_entities','finance_parties') then
        public.can_reach_module(v_wf.organization_id, 'finance')
        or public.can_reach_module(v_wf.organization_id, 'governance')
      when p_subject_type like 'crm\_%' or p_subject_type = 'comms_log' then
        public.can_reach_module(v_wf.organization_id, 'relationships')
      when p_subject_type = 'knowledge_entries' then public.can_reach_module(v_wf.organization_id, 'records')
      when p_subject_type like 'finance\_%' then public.can_reach_module(v_wf.organization_id, 'finance')
      when p_subject_type like 'gov\_%' then public.can_reach_module(v_wf.organization_id, 'governance')
      else public.can_reach_module(v_wf.organization_id, 'work')
    end;
    execute format('select exists (select 1 from public.%I where organization_id = $1 and id = $2)',
                   p_subject_type)
      into v_exists using v_wf.organization_id, p_subject_id;
    if not v_reach or not v_exists then
      return jsonb_build_object('error', 'bad_subject');
    end if;
    v_links := jsonb_build_array(jsonb_build_object('entity_type', p_subject_type, 'entity_id', p_subject_id));
  end if;
  if p_run_id is not null and not exists (
    select 1
      from public.helm_proposals hp
     where hp.execution_id = p_run_id
       and hp.organization_id = v_wf.organization_id
       and hp.status = 'confirmed'
       and hp.tool_id = 'work.start_workflow'
       and hp.params ->> 'workflow_id' = p_workflow::text
       and (hp.params ->> 'subject_type') is not distinct from p_subject_type
       and (hp.params ->> 'subject_id') is not distinct from p_subject_id::text
  ) then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  v_run := coalesce(p_run_id, gen_random_uuid());
  insert into public.workflow_runs (id, organization_id, workflow_id, status, subject_type, subject_id)
  values (v_run, v_wf.organization_id, v_wf.id, 'running', p_subject_type, p_subject_id);
  for v_step in select * from jsonb_array_elements(v_wf.steps) loop
    insert into public.tasks (organization_id, title, source_type, source_id, links)
    values (v_wf.organization_id, v_step ->> 'title', 'workflow_run', v_run, v_links);
  end loop;
  update public.workflow_runs set status = 'done' where id = v_run;
  return jsonb_build_object('id', v_run);
end;
$$;

revoke all on function ops_private.ops_start_workflow(uuid, text, uuid, uuid)
  from public, anon, authenticated, service_role;
grant execute on function ops_private.ops_start_workflow(uuid, text, uuid, uuid)
  to authenticated, service_role;

drop function if exists public.ops_start_workflow(uuid, text, uuid);
create or replace function public.ops_start_workflow(
  p_workflow uuid,
  p_subject_type text default null,
  p_subject_id uuid default null,
  p_run_id uuid default null
) returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return ops_private.ops_start_workflow(p_workflow, p_subject_type, p_subject_id, p_run_id);
end;
$$;

revoke all on function public.ops_start_workflow(uuid, text, uuid, uuid) from public;
revoke all on function public.ops_start_workflow(uuid, text, uuid, uuid) from anon;
grant execute on function public.ops_start_workflow(uuid, text, uuid, uuid)
  to authenticated, service_role;

commit;
