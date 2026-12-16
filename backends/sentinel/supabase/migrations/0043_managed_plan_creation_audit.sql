-- ADR-0037 migration 0043: managed plan creation audit. These rows record
-- accepted and refused plan creation as evidence only; they do not authorize
-- dispatch, prove network delivery, device execution, device stop/rollback,
-- data access or production connectivity. Actor references are membership-row
-- identifiers, never auth user identifiers. Plan creation still has no
-- client-supplied idempotency identity, so this migration audits the mutation
-- but does not claim exact retry reconciliation.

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
    or (action='create_plan' and outcome in ('created','refused'))
  );

create or replace function sentinel_private.sentinel_managed_create_plan(
  p_org uuid, p_asset uuid, p_enrollment uuid, p_grant uuid,
  p_parameters_hex text, p_parameters_digest text, p_expires_at timestamptz
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_caller uuid := auth.uid();
  v_now timestamptz;
  v_enrollment public.sentinel_managed_enrollments%rowtype;
  v_grant public.sentinel_managed_grants%rowtype;
  v_parameters bytea;
  v_plan uuid;
  v_caller_membership uuid;
  v_caller_member_role text;
  v_actor_role text;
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
    'subject_membership_id',v_caller_membership::text,
    'target_asset_id',p_asset::text,
    'target_enrollment_id',p_enrollment::text,
    'target_grant_id',p_grant::text,
    'parameters_digest',p_parameters_digest
  ));

  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
     or v_caller is null or p_org is null or p_asset is null
     or p_enrollment is null or p_grant is null or p_expires_at is null
     or p_parameters_hex is null or length(p_parameters_hex) > 65536
     or length(p_parameters_hex) % 2 <> 0 or p_parameters_hex !~ '^[0-9a-f]*$'
     or p_parameters_digest is null or p_parameters_digest !~ '^[0-9a-f]{64}$' then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'create_plan','refused',v_actor_role,v_detail);
    return null;
  end if;
  v_parameters := pg_catalog.decode(p_parameters_hex,'hex');
  if pg_catalog.encode(extensions.digest(v_parameters,'sha256'),'hex') <> p_parameters_digest then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'create_plan','refused',v_actor_role,v_detail);
    return null;
  end if;
  if not exists (select 1 from public.organization_members
    where organization_id=p_org and user_id=v_caller and role in ('owner','admin')) then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'create_plan','refused',v_actor_role,v_detail);
    return null;
  end if;

  perform 1 from public.organizations where id=p_org
    and deletion_requested_at is null for update;
  if not found then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'create_plan','refused',v_actor_role,v_detail);
    return null;
  end if;
  perform 1 from public.sentinel_assets
    where organization_id=p_org and id=p_asset and archived_at is null
      and kind in ('host','device') for update;
  if not found then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'create_plan','refused',v_actor_role,v_detail);
    return null;
  end if;
  select * into v_enrollment from public.sentinel_managed_enrollments
    where organization_id=p_org and asset_id=p_asset and id=p_enrollment for update;
  if not found then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'create_plan','refused',v_actor_role,v_detail);
    return null;
  end if;
  select * into v_grant from public.sentinel_managed_grants
    where organization_id=p_org and asset_id=p_asset
      and enrollment_id=p_enrollment and id=p_grant for update;
  if not found or v_grant.actor_id <> v_caller then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'create_plan','refused',v_actor_role,v_detail);
    return null;
  end if;
  v_detail := v_detail || pg_catalog.jsonb_build_object(
    'policy_capability',v_grant.capability,
    'policy_version',v_grant.policy_version
  );

  perform 1 from public.organization_members
    where organization_id=p_org
      and user_id in (v_caller,v_enrollment.enrolled_by,v_grant.granted_by)
    order by user_id for share;
  if exists (select 1 from pg_catalog.unnest(array[v_caller,v_enrollment.enrolled_by,v_grant.granted_by]) person(user_id)
    where not exists (select 1 from public.organization_members m
      where m.organization_id=p_org and m.user_id=person.user_id
        and m.role in ('owner','admin'))) then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'create_plan','refused',v_actor_role,v_detail);
    return null;
  end if;

  v_now := pg_catalog.clock_timestamp();
  if p_expires_at <= v_now or p_expires_at > v_enrollment.expires_at
     or p_expires_at > v_grant.expires_at or v_now >= v_enrollment.expires_at
     or v_now >= v_grant.expires_at
     or exists (select 1 from public.sentinel_managed_enrollment_revocations
       where organization_id=p_org and enrollment_id=p_enrollment)
     or exists (select 1 from public.sentinel_managed_grant_revocations
       where organization_id=p_org and grant_id=p_grant)
     or exists (select 1 from public.sentinel_managed_enrollments e
       where e.organization_id=p_org and e.asset_id=p_asset and e.id<>p_enrollment
         and e.expires_at>v_now and not exists (
           select 1 from public.sentinel_managed_enrollment_revocations r
            where r.organization_id=p_org and r.enrollment_id=e.id))
     or not sentinel_private.sentinel_managed_parameters_valid(
       v_grant.capability,v_grant.policy_version,v_parameters) then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'create_plan','refused',v_actor_role,v_detail);
    return null;
  end if;

  insert into public.sentinel_managed_plans
    (organization_id,asset_id,enrollment_id,grant_id,actor_id,capability,
      policy_version,parameters_digest,parameters,created_at,expires_at)
    values (p_org,p_asset,p_enrollment,p_grant,v_caller,v_grant.capability,
      v_grant.policy_version,p_parameters_digest,v_parameters,v_now,p_expires_at)
    returning id into v_plan;
  perform sentinel_private.sentinel_managed_plan_audit(
    p_org,'create_plan','created',v_actor_role,
    v_detail || pg_catalog.jsonb_build_object(
      'target_plan_id',v_plan::text,
      'evidence_plan_id',v_plan::text));
  return v_plan;
end;
$$;
