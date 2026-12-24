-- ADR-0037 migration 0036: dispatcher-only immediate pre-execution authority
-- rechecks. A 'ready' result is only a serialized database check at that
-- instant. It is not proof of network dispatch, device execution, device
-- stop/rollback, data access or production connectivity.

-- Keep claim-time validation and pre-execution validation in one internal
-- implementation. The two public boundaries differ only in retry semantics:
-- first-dispatch claiming reconciles an existing claim before validation,
-- while pre-execution validation must evaluate current authority every time.
create function sentinel_private.sentinel_managed_dispatch_authority_state(
  p_org uuid,p_command uuid,p_reconcile_existing boolean
) returns text language plpgsql security definer set search_path=''
as $$
declare
  v_org public.organizations%rowtype;
  v_asset public.sentinel_assets%rowtype;
  v_enrollment public.sentinel_managed_enrollments%rowtype;
  v_grant public.sentinel_managed_grants%rowtype;
  v_plan public.sentinel_managed_plans%rowtype;
  v_approval public.sentinel_managed_approvals%rowtype;
  v_command public.sentinel_managed_commands%rowtype;
  v_signer_key public.sentinel_managed_signer_keys%rowtype;
  v_now timestamptz;
  v_people uuid[];
  v_has_claim boolean;
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
    or p_org is null or p_command is null or p_reconcile_existing is null then
    return 'refused';
  end if;

  -- Lock parent-to-child in the same organization serialization order as
  -- admission, cancellation, revocation and receipts. Read the immutable
  -- command/plan identities only after that parent lock exists.
  select * into v_org from public.organizations where id=p_org for update;
  if not found then return 'refused'; end if;

  select * into v_command from public.sentinel_managed_commands
    where organization_id=p_org and id=p_command;
  if not found then return 'refused'; end if;
  select * into v_plan from public.sentinel_managed_plans
    where organization_id=p_org and id=v_command.plan_id;
  if not found then return 'refused'; end if;

  select * into v_asset from public.sentinel_assets
    where organization_id=p_org and id=v_command.asset_id for update;
  if not found then return 'refused'; end if;
  select * into v_enrollment from public.sentinel_managed_enrollments
    where organization_id=p_org and asset_id=v_command.asset_id
      and id=v_command.enrollment_id for update;
  if not found then return 'refused'; end if;
  select * into v_grant from public.sentinel_managed_grants
    where organization_id=p_org and asset_id=v_command.asset_id
      and enrollment_id=v_command.enrollment_id and id=v_plan.grant_id for update;
  if not found then return 'refused'; end if;
  perform 1 from public.sentinel_managed_plans
    where organization_id=p_org and id=v_plan.id and asset_id=v_command.asset_id
      and enrollment_id=v_command.enrollment_id and grant_id=v_grant.id
      and actor_id=v_plan.actor_id and capability=v_plan.capability
      and policy_version=v_plan.policy_version
      and parameters_digest=v_plan.parameters_digest and expires_at=v_plan.expires_at
    for update;
  if not found then return 'refused'; end if;
  select * into v_approval from public.sentinel_managed_approvals
    where organization_id=p_org and asset_id=v_command.asset_id
      and enrollment_id=v_command.enrollment_id and plan_id=v_plan.id
      and id=v_command.approval_id for update;
  if not found then return 'refused'; end if;
  perform 1 from public.sentinel_managed_commands
    where organization_id=p_org and id=p_command for update;
  if not found then return 'refused'; end if;

  select exists (select 1 from public.sentinel_managed_dispatch_claims
    where organization_id=p_org and command_id=p_command) into v_has_claim;

  -- First-dispatch claiming uses this early result only for exact lost-response
  -- reconciliation. Pre-execution validation passes false here and therefore
  -- always evaluates the current authority chain below.
  if v_has_claim and p_reconcile_existing then
    return 'already_claimed';
  end if;

  select * into v_signer_key from public.sentinel_managed_signer_keys
    where organization_id=p_org and key_id=v_command.signer_key_id for share;
  if not found or v_signer_key.revoked_at is not null
     or v_signer_key.key_fingerprint<>v_command.signer_key_fingerprint then
    return 'refused';
  end if;

  v_people := array[v_plan.actor_id,v_enrollment.enrolled_by,v_grant.granted_by,v_approval.approved_by];
  perform 1 from public.organization_members
    where organization_id=p_org and user_id=any(v_people)
    order by user_id for share;
  if exists (select 1 from pg_catalog.unnest(v_people) as person(user_id)
    where not exists (select 1 from public.organization_members m
      where m.organization_id=p_org and m.user_id=person.user_id
        and m.role in ('owner','admin'))) then
    return 'refused';
  end if;

  v_now := pg_catalog.clock_timestamp();
  if v_org.deletion_requested_at is not null
     or v_org.managed_execution_paused_at is not null
     or v_asset.archived_at is not null
     or v_asset.kind not in ('host','device')
     or v_now >= v_command.expires_at
     or v_now >= v_enrollment.expires_at or v_now >= v_grant.expires_at
     or v_now >= v_plan.expires_at or v_now >= v_approval.expires_at
     or exists (select 1 from public.sentinel_managed_enrollment_revocations
       where organization_id=p_org and enrollment_id=v_enrollment.id)
     or exists (select 1 from public.sentinel_managed_grant_revocations
       where organization_id=p_org and grant_id=v_grant.id)
     or exists (select 1 from public.sentinel_managed_approval_withdrawals
       where organization_id=p_org and plan_id=v_plan.id)
     or exists (select 1 from public.sentinel_managed_enrollments e
       where e.organization_id=p_org and e.asset_id=v_asset.id
         and e.id<>v_enrollment.id and e.expires_at>v_now
         and not exists (select 1 from public.sentinel_managed_enrollment_revocations r
           where r.organization_id=p_org and r.enrollment_id=e.id))
     or exists (select 1 from public.sentinel_managed_command_cancellations
       where organization_id=p_org and command_id=p_command)
     or exists (select 1 from public.sentinel_managed_command_receipts
       where organization_id=p_org and command_id=p_command) then
    return 'refused';
  end if;

  if v_has_claim then return 'current'; end if;
  return 'unclaimed';
end $$;

-- Re-express first claiming over the shared validation implementation. The
-- externally visible behavior is deliberately unchanged: an existing claim
-- reconciles exactly even after later revocation, while a new claim requires
-- current authority and writes the only dispatch reservation.
create or replace function sentinel_private.sentinel_managed_begin_dispatch(
  p_org uuid,p_command uuid
) returns text language plpgsql security definer set search_path=''
as $$
declare
  v_state text;
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
    or p_org is null or p_command is null then
    return 'refused';
  end if;

  v_state := sentinel_private.sentinel_managed_dispatch_authority_state(
    p_org,p_command,true);
  if v_state='already_claimed' then
    return 'already_claimed';
  end if;
  if v_state<>'unclaimed' then
    return 'refused';
  end if;

  insert into public.sentinel_managed_dispatch_claims
    (organization_id,command_id,claimed_at)
    values (p_org,p_command,pg_catalog.clock_timestamp());
  return 'claimed';
end $$;

create function sentinel_private.sentinel_managed_recheck_execution(
  p_org uuid,p_command uuid
) returns text language plpgsql security definer set search_path=''
as $$
declare
  v_state text;
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
    or p_org is null or p_command is null then
    return 'refused';
  end if;

  v_state := sentinel_private.sentinel_managed_dispatch_authority_state(
    p_org,p_command,false);
  if v_state='current' then
    return 'ready';
  end if;
  return 'refused';
end $$;

create function public.sentinel_managed_recheck_execution(
  p_org uuid,p_command uuid
) returns text language plpgsql security invoker set search_path=''
as $$
begin
  return sentinel_private.sentinel_managed_recheck_execution(p_org,p_command);
end;
$$;

revoke all on function
  sentinel_private.sentinel_managed_dispatch_authority_state(uuid,uuid,boolean),
  sentinel_private.sentinel_managed_recheck_execution(uuid,uuid),
  public.sentinel_managed_recheck_execution(uuid,uuid)
  from public, anon, authenticated, service_role,
    sentinel_command_verifier, sentinel_receipt_verifier, sentinel_enrollment_verifier,
    sentinel_dispatcher;
grant execute on function
  sentinel_private.sentinel_managed_recheck_execution(uuid,uuid),
  public.sentinel_managed_recheck_execution(uuid,uuid)
  to sentinel_dispatcher;

comment on function public.sentinel_managed_recheck_execution(uuid,uuid) is
  'ADR-0037 immediate pre-execution authority recheck for the dedicated dispatcher principal; ready is not execution proof.';
