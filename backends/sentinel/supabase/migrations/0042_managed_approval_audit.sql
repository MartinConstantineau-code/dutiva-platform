-- ADR-0037 migration 0042: plan approval action audit and exact approval
-- retry reconciliation. These rows are evidence only; they do not authorize
-- dispatch, prove network delivery, device execution, device stop/rollback,
-- data access or production connectivity. Actor references are membership-row
-- identifiers, never auth user identifiers.

alter table public.sentinel_managed_audit_events
  drop constraint if exists sentinel_managed_audit_events_action_outcome;
alter table public.sentinel_managed_audit_events
  add constraint sentinel_managed_audit_events_action_outcome check (
    (action='begin_dispatch' and outcome in ('claimed','already_claimed','refused'))
    or (action='recheck_execution' and outcome in ('ready','refused'))
    or (action='dispatch_work' and outcome in ('returned','refused'))
    or (action='issue_grant' and outcome in ('issued','refused'))
    or (action='revoke_grant' and outcome in ('revoked','already_revoked','refused'))
    or (action='approve_plan' and outcome in ('approved','already_approved','refused'))
    or (action='withdraw_approval' and outcome in ('withdrawn','already_withdrawn','refused'))
  );

create function sentinel_private.sentinel_managed_plan_audit(
  p_org uuid,
  p_action text,
  p_outcome text,
  p_actor_role text,
  p_detail jsonb
) returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_org is null or not exists (
    select 1 from public.organizations where id=p_org
  ) then
    return;
  end if;
  perform sentinel_private.sentinel_managed_audit_append(
    p_org,null,p_action,p_outcome,p_actor_role,coalesce(p_detail,'{}'::jsonb));
end;
$$;

revoke all on function sentinel_private.sentinel_managed_plan_audit(uuid,text,text,text,jsonb)
  from public, anon, authenticated, service_role, sentinel_audit_exporter,
    sentinel_dispatcher, sentinel_command_verifier, sentinel_receipt_verifier,
    sentinel_enrollment_verifier;

create or replace function sentinel_private.sentinel_managed_approve_plan(
  p_org uuid, p_plan uuid, p_parameters_digest text, p_expires_at timestamptz
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_caller uuid := auth.uid();
  v_now timestamptz;
  v_plan public.sentinel_managed_plans%rowtype;
  v_enrollment public.sentinel_managed_enrollments%rowtype;
  v_grant public.sentinel_managed_grants%rowtype;
  v_approval uuid;
  v_existing_approval uuid;
  v_caller_membership uuid;
  v_caller_member_role text;
  v_actor_role text;
  v_subject_membership uuid;
  v_detail jsonb;
begin
  select id,role into v_caller_membership,v_caller_member_role from public.organization_members
    where organization_id=p_org and user_id=v_caller;
  v_actor_role := case
    when v_caller is null then 'unknown_caller'
    when v_caller_member_role in ('owner','admin') then 'tenant_admin'
    when v_caller_member_role='member' then 'tenant_member'
    else 'authenticated_caller' end;
  v_detail := pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
    'actor_membership_id',v_caller_membership::text,
    'target_plan_id',p_plan::text,
    'parameters_digest',p_parameters_digest
  ));

  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
     or v_caller is null or p_org is null or p_plan is null or p_expires_at is null
     or p_parameters_digest is null or p_parameters_digest !~ '^[0-9a-f]{64}$' then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'approve_plan','refused',v_actor_role,v_detail);
    return null;
  end if;
  if not exists (select 1 from public.organization_members
    where organization_id=p_org and user_id=v_caller and role in ('owner','admin')) then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'approve_plan','refused',v_actor_role,v_detail);
    return null;
  end if;

  select * into v_plan from public.sentinel_managed_plans
    where organization_id=p_org and id=p_plan;
  if not found or v_plan.parameters_digest <> p_parameters_digest then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'approve_plan','refused',v_actor_role,v_detail);
    return null;
  end if;
  select id into v_subject_membership from public.organization_members
    where organization_id=p_org and user_id=v_plan.actor_id;
  v_detail := v_detail || pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
    'subject_membership_id',v_subject_membership::text,
    'target_asset_id',v_plan.asset_id::text,
    'target_enrollment_id',v_plan.enrollment_id::text,
    'target_grant_id',v_plan.grant_id::text,
    'policy_capability',v_plan.capability,
    'policy_version',v_plan.policy_version
  ));

  perform 1 from public.organizations where id=p_org
    and deletion_requested_at is null for update;
  if not found then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'approve_plan','refused',v_actor_role,v_detail);
    return null;
  end if;
  perform 1 from public.sentinel_assets
    where organization_id=p_org and id=v_plan.asset_id and archived_at is null
      and kind in ('host','device') for update;
  if not found then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'approve_plan','refused',v_actor_role,v_detail);
    return null;
  end if;
  select * into v_enrollment from public.sentinel_managed_enrollments
    where organization_id=p_org and asset_id=v_plan.asset_id
      and id=v_plan.enrollment_id for update;
  if not found then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'approve_plan','refused',v_actor_role,v_detail);
    return null;
  end if;
  select * into v_grant from public.sentinel_managed_grants
    where organization_id=p_org and asset_id=v_plan.asset_id
      and enrollment_id=v_plan.enrollment_id and id=v_plan.grant_id for update;
  if not found then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'approve_plan','refused',v_actor_role,v_detail);
    return null;
  end if;
  perform 1 from public.sentinel_managed_plans
    where organization_id=p_org and id=p_plan and asset_id=v_plan.asset_id
      and enrollment_id=v_plan.enrollment_id and grant_id=v_plan.grant_id
      and actor_id=v_plan.actor_id and capability=v_plan.capability
      and policy_version=v_plan.policy_version
      and parameters_digest=p_parameters_digest and expires_at=v_plan.expires_at
    for update;
  if not found then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'approve_plan','refused',v_actor_role,v_detail);
    return null;
  end if;

  perform 1 from public.organization_members
    where organization_id=p_org
      and user_id in (v_caller,v_plan.actor_id,v_enrollment.enrolled_by,v_grant.granted_by)
    order by user_id for share;
  if exists (select 1 from pg_catalog.unnest(array[v_caller,v_plan.actor_id,v_enrollment.enrolled_by,v_grant.granted_by]) person(user_id)
    where not exists (select 1 from public.organization_members m
      where m.organization_id=p_org and m.user_id=person.user_id
        and m.role in ('owner','admin'))) then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'approve_plan','refused',v_actor_role,v_detail);
    return null;
  end if;

  v_now := pg_catalog.clock_timestamp();
  if p_expires_at <= v_now or p_expires_at > v_plan.expires_at
     or v_now >= v_enrollment.expires_at or v_now >= v_grant.expires_at
     or v_now >= v_plan.expires_at
     or exists (select 1 from public.sentinel_managed_enrollment_revocations
       where organization_id=p_org and enrollment_id=v_plan.enrollment_id)
     or exists (select 1 from public.sentinel_managed_grant_revocations
       where organization_id=p_org and grant_id=v_plan.grant_id)
     or exists (select 1 from public.sentinel_managed_approval_withdrawals
       where organization_id=p_org and plan_id=p_plan)
     or exists (select 1 from public.sentinel_managed_enrollments e
       where e.organization_id=p_org and e.asset_id=v_plan.asset_id
         and e.id<>v_plan.enrollment_id and e.expires_at>v_now and not exists (
           select 1 from public.sentinel_managed_enrollment_revocations r
            where r.organization_id=p_org and r.enrollment_id=e.id)) then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'approve_plan','refused',v_actor_role,v_detail);
    return null;
  end if;

  insert into public.sentinel_managed_approvals
    (organization_id,asset_id,enrollment_id,plan_id,approved_by,created_at,expires_at)
    values (p_org,v_plan.asset_id,v_plan.enrollment_id,p_plan,v_caller,v_now,p_expires_at)
    on conflict (organization_id,plan_id) do nothing
    returning id into v_approval;
  if v_approval is null then
    select id into v_existing_approval from public.sentinel_managed_approvals
      where organization_id=p_org and plan_id=p_plan
        and approved_by=v_caller and expires_at=p_expires_at;
    if v_existing_approval is not null then
      perform sentinel_private.sentinel_managed_plan_audit(
        p_org,'approve_plan','already_approved',v_actor_role,
        v_detail || pg_catalog.jsonb_build_object('evidence_approval_id',v_existing_approval::text));
      return v_existing_approval;
    end if;
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'approve_plan','refused',v_actor_role,v_detail);
    return null;
  end if;

  perform sentinel_private.sentinel_managed_plan_audit(
    p_org,'approve_plan','approved',v_actor_role,
    v_detail || pg_catalog.jsonb_build_object('evidence_approval_id',v_approval::text));
  return v_approval;
end;
$$;

create or replace function sentinel_private.sentinel_managed_withdraw_approval(
  p_org uuid, p_plan uuid
) returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_caller uuid := auth.uid();
  v_approval public.sentinel_managed_approvals%rowtype;
  v_plan public.sentinel_managed_plans%rowtype;
  v_caller_membership uuid;
  v_caller_member_role text;
  v_actor_role text;
  v_subject_membership uuid;
  v_detail jsonb;
  v_withdrawn boolean;
begin
  select id,role into v_caller_membership,v_caller_member_role from public.organization_members
    where organization_id=p_org and user_id=v_caller;
  v_actor_role := case
    when v_caller is null then 'unknown_caller'
    when v_caller_member_role in ('owner','admin') then 'tenant_admin'
    when v_caller_member_role='member' then 'tenant_member'
    else 'authenticated_caller' end;
  v_detail := pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
    'actor_membership_id',v_caller_membership::text,
    'target_plan_id',p_plan::text
  ));

  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
     or v_caller is null or p_org is null or p_plan is null then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'withdraw_approval','refused',v_actor_role,v_detail);
    return false;
  end if;
  if not exists (select 1 from public.organization_members
    where organization_id=p_org and user_id=v_caller and role in ('owner','admin')) then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'withdraw_approval','refused',v_actor_role,v_detail);
    return false;
  end if;
  perform 1 from public.organizations where id=p_org for update;
  if not found then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'withdraw_approval','refused',v_actor_role,v_detail);
    return false;
  end if;
  select * into v_approval from public.sentinel_managed_approvals
    where organization_id=p_org and plan_id=p_plan;
  if not found then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'withdraw_approval','refused',v_actor_role,v_detail);
    return false;
  end if;
  select * into v_plan from public.sentinel_managed_plans
    where organization_id=p_org and id=p_plan;
  if found then
    select id into v_subject_membership from public.organization_members
      where organization_id=p_org and user_id=v_plan.actor_id;
    v_detail := v_detail || pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
      'subject_membership_id',v_subject_membership::text,
      'target_asset_id',v_plan.asset_id::text,
      'target_enrollment_id',v_plan.enrollment_id::text,
      'target_grant_id',v_plan.grant_id::text,
      'policy_capability',v_plan.capability,
      'policy_version',v_plan.policy_version,
      'parameters_digest',v_plan.parameters_digest,
      'evidence_approval_id',v_approval.id::text
    ));
  end if;
  perform 1 from public.sentinel_assets
    where organization_id=p_org and id=v_approval.asset_id for update;
  if not found then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'withdraw_approval','refused',v_actor_role,v_detail);
    return false;
  end if;
  perform 1 from public.sentinel_managed_enrollments
    where organization_id=p_org and asset_id=v_approval.asset_id
      and id=v_approval.enrollment_id for update;
  if not found then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'withdraw_approval','refused',v_actor_role,v_detail);
    return false;
  end if;
  perform 1 from public.organization_members
    where organization_id=p_org and user_id=v_caller
      and role in ('owner','admin') for share;
  if not found then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'withdraw_approval','refused',v_actor_role,v_detail);
    return false;
  end if;

  insert into public.sentinel_managed_approval_withdrawals
    (organization_id,plan_id,withdrawn_by)
    values (p_org,p_plan,v_caller)
    on conflict (organization_id,plan_id) do nothing
    returning true into v_withdrawn;
  perform sentinel_private.sentinel_managed_plan_audit(
    p_org,'withdraw_approval',case when v_withdrawn then 'withdrawn' else 'already_withdrawn' end,
    v_actor_role,v_detail);
  return true;
end;
$$;
