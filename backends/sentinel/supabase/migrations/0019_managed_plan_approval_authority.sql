-- ADR-0037 migration 0019: authenticated plan creation, approval and withdrawal.
-- Requires 0015-0018. These records remain inert: there is no command
-- admission, signed dispatch, device executor or permission to change a client.

-- Individual plans and approvals are authenticated member acts. The broad
-- service role must not be able to fabricate them outside those RPCs.
revoke insert on public.sentinel_managed_plans,
  public.sentinel_managed_approvals,
  public.sentinel_managed_approval_withdrawals from service_role;

create function sentinel_private.sentinel_managed_create_plan(
  p_org uuid, p_asset uuid, p_enrollment uuid, p_grant uuid,
  p_parameters_digest text, p_expires_at timestamptz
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
  v_plan uuid;
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
     or v_caller is null or p_org is null or p_asset is null
     or p_enrollment is null or p_grant is null or p_expires_at is null
     or p_parameters_digest is null or p_parameters_digest !~ '^[0-9a-f]{64}$' then
    return null;
  end if;
  if not exists (select 1 from public.organization_members
    where organization_id=p_org and user_id=v_caller and role in ('owner','admin')) then
    return null;
  end if;

  perform 1 from public.organizations where id=p_org
    and deletion_requested_at is null for update;
  if not found then return null; end if;
  perform 1 from public.sentinel_assets
    where organization_id=p_org and id=p_asset and archived_at is null
      and kind in ('host','device') for update;
  if not found then return null; end if;
  select * into v_enrollment from public.sentinel_managed_enrollments
    where organization_id=p_org and asset_id=p_asset and id=p_enrollment for update;
  if not found then return null; end if;
  select * into v_grant from public.sentinel_managed_grants
    where organization_id=p_org and asset_id=p_asset
      and enrollment_id=p_enrollment and id=p_grant for update;
  if not found or v_grant.actor_id <> v_caller then return null; end if;

  perform 1 from public.organization_members
    where organization_id=p_org
      and user_id in (v_caller,v_enrollment.enrolled_by,v_grant.granted_by)
    order by user_id for share;
  if exists (select 1 from pg_catalog.unnest(array[v_caller,v_enrollment.enrolled_by,v_grant.granted_by]) person(user_id)
    where not exists (select 1 from public.organization_members m
      where m.organization_id=p_org and m.user_id=person.user_id
        and m.role in ('owner','admin'))) then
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
            where r.organization_id=p_org and r.enrollment_id=e.id)) then
    return null;
  end if;

  insert into public.sentinel_managed_plans
    (organization_id,asset_id,enrollment_id,grant_id,actor_id,capability,
      policy_version,parameters_digest,created_at,expires_at)
    values (p_org,p_asset,p_enrollment,p_grant,v_caller,v_grant.capability,
      v_grant.policy_version,p_parameters_digest,v_now,p_expires_at)
    returning id into v_plan;
  return v_plan;
end;
$$;

create function sentinel_private.sentinel_managed_approve_plan(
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
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
     or v_caller is null or p_org is null or p_plan is null or p_expires_at is null
     or p_parameters_digest is null or p_parameters_digest !~ '^[0-9a-f]{64}$' then
    return null;
  end if;
  if not exists (select 1 from public.organization_members
    where organization_id=p_org and user_id=v_caller and role in ('owner','admin')) then
    return null;
  end if;

  select * into v_plan from public.sentinel_managed_plans
    where organization_id=p_org and id=p_plan;
  if not found or v_plan.parameters_digest <> p_parameters_digest then return null; end if;

  perform 1 from public.organizations where id=p_org
    and deletion_requested_at is null for update;
  if not found then return null; end if;
  perform 1 from public.sentinel_assets
    where organization_id=p_org and id=v_plan.asset_id and archived_at is null
      and kind in ('host','device') for update;
  if not found then return null; end if;
  select * into v_enrollment from public.sentinel_managed_enrollments
    where organization_id=p_org and asset_id=v_plan.asset_id
      and id=v_plan.enrollment_id for update;
  if not found then return null; end if;
  select * into v_grant from public.sentinel_managed_grants
    where organization_id=p_org and asset_id=v_plan.asset_id
      and enrollment_id=v_plan.enrollment_id and id=v_plan.grant_id for update;
  if not found then return null; end if;
  perform 1 from public.sentinel_managed_plans
    where organization_id=p_org and id=p_plan and asset_id=v_plan.asset_id
      and enrollment_id=v_plan.enrollment_id and grant_id=v_plan.grant_id
      and actor_id=v_plan.actor_id and capability=v_plan.capability
      and policy_version=v_plan.policy_version
      and parameters_digest=p_parameters_digest and expires_at=v_plan.expires_at
    for update;
  if not found then return null; end if;

  perform 1 from public.organization_members
    where organization_id=p_org
      and user_id in (v_caller,v_plan.actor_id,v_enrollment.enrolled_by,v_grant.granted_by)
    order by user_id for share;
  if exists (select 1 from pg_catalog.unnest(array[v_caller,v_plan.actor_id,v_enrollment.enrolled_by,v_grant.granted_by]) person(user_id)
    where not exists (select 1 from public.organization_members m
      where m.organization_id=p_org and m.user_id=person.user_id
        and m.role in ('owner','admin'))) then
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
    return null;
  end if;

  insert into public.sentinel_managed_approvals
    (organization_id,asset_id,enrollment_id,plan_id,approved_by,created_at,expires_at)
    values (p_org,v_plan.asset_id,v_plan.enrollment_id,p_plan,v_caller,v_now,p_expires_at)
    on conflict (organization_id,plan_id) do nothing
    returning id into v_approval;
  return v_approval;
end;
$$;

create function sentinel_private.sentinel_managed_withdraw_approval(
  p_org uuid, p_plan uuid
) returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_caller uuid := auth.uid();
  v_approval public.sentinel_managed_approvals%rowtype;
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
     or v_caller is null or p_org is null or p_plan is null then return false; end if;
  if not exists (select 1 from public.organization_members
    where organization_id=p_org and user_id=v_caller and role in ('owner','admin')) then
    return false;
  end if;
  perform 1 from public.organizations where id=p_org for update;
  if not found then return false; end if;
  select * into v_approval from public.sentinel_managed_approvals
    where organization_id=p_org and plan_id=p_plan;
  if not found then return false; end if;
  perform 1 from public.sentinel_assets
    where organization_id=p_org and id=v_approval.asset_id for update;
  if not found then return false; end if;
  perform 1 from public.sentinel_managed_enrollments
    where organization_id=p_org and asset_id=v_approval.asset_id
      and id=v_approval.enrollment_id for update;
  if not found then return false; end if;
  perform 1 from public.organization_members
    where organization_id=p_org and user_id=v_caller
      and role in ('owner','admin') for share;
  if not found then return false; end if;

  insert into public.sentinel_managed_approval_withdrawals
    (organization_id,plan_id,withdrawn_by)
    values (p_org,p_plan,v_caller)
    on conflict (organization_id,plan_id) do nothing;
  return true;
end;
$$;

revoke all on function sentinel_private.sentinel_managed_create_plan(uuid,uuid,uuid,uuid,text,timestamptz),
  sentinel_private.sentinel_managed_approve_plan(uuid,uuid,text,timestamptz),
  sentinel_private.sentinel_managed_withdraw_approval(uuid,uuid)
  from public, anon, authenticated, service_role;
grant execute on function sentinel_private.sentinel_managed_create_plan(uuid,uuid,uuid,uuid,text,timestamptz),
  sentinel_private.sentinel_managed_approve_plan(uuid,uuid,text,timestamptz),
  sentinel_private.sentinel_managed_withdraw_approval(uuid,uuid) to authenticated;

create function public.sentinel_managed_create_plan(
  p_org uuid, p_asset uuid, p_enrollment uuid, p_grant uuid,
  p_parameters_digest text, p_expires_at timestamptz
) returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return sentinel_private.sentinel_managed_create_plan(p_org,p_asset,p_enrollment,p_grant,
    p_parameters_digest,p_expires_at);
end;
$$;

create function public.sentinel_managed_approve_plan(
  p_org uuid, p_plan uuid, p_parameters_digest text, p_expires_at timestamptz
) returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return sentinel_private.sentinel_managed_approve_plan(p_org,p_plan,p_parameters_digest,p_expires_at);
end;
$$;

create function public.sentinel_managed_withdraw_approval(
  p_org uuid, p_plan uuid
) returns boolean
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return sentinel_private.sentinel_managed_withdraw_approval(p_org,p_plan);
end;
$$;

revoke all on function public.sentinel_managed_create_plan(uuid,uuid,uuid,uuid,text,timestamptz),
  public.sentinel_managed_approve_plan(uuid,uuid,text,timestamptz),
  public.sentinel_managed_withdraw_approval(uuid,uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.sentinel_managed_create_plan(uuid,uuid,uuid,uuid,text,timestamptz),
  public.sentinel_managed_approve_plan(uuid,uuid,text,timestamptz),
  public.sentinel_managed_withdraw_approval(uuid,uuid) to authenticated;

comment on function public.sentinel_managed_approve_plan(uuid,uuid,text,timestamptz) is
  'Authenticated exact approval record for an inert managed plan; never execution authority.';
