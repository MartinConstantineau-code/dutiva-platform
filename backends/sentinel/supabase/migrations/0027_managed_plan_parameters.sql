-- ADR-0037 migration 0027: persist exact approved operation parameters with
-- their plan. A digest alone proves binding but cannot dispatch, review or
-- audit the operation. The payload is still opaque bytes: typed per-capability
-- validation and immutable product policy definitions remain separate gates.

-- Migration 0019's digest-only plans cannot be backfilled: their exact payload
-- was never stored. Refuse to carry such rows forward silently. Fresh installs
-- have no rows here; an operator with rows must export/re-create them through
-- a reviewed migration before applying this one.
alter table public.sentinel_managed_plans
  add column parameters bytea;
do $$
begin
  if exists (select 1 from public.sentinel_managed_plans) then
    raise exception 'digest-only managed plans cannot be migrated without their exact parameters';
  end if;
end $$;
alter table public.sentinel_managed_plans
  alter column parameters set not null,
  add constraint sentinel_managed_plans_parameters_binding check (
    octet_length(parameters) <= 32768
    and parameters_digest = pg_catalog.encode(extensions.digest(parameters,'sha256'),'hex')
  );

-- Replace the digest-only creation RPC rather than leaving its weaker overload
-- available beside this one.
drop function public.sentinel_managed_create_plan(uuid,uuid,uuid,uuid,text,timestamptz);
drop function sentinel_private.sentinel_managed_create_plan(uuid,uuid,uuid,uuid,text,timestamptz);

create function sentinel_private.sentinel_managed_create_plan(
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
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
     or v_caller is null or p_org is null or p_asset is null
     or p_enrollment is null or p_grant is null or p_expires_at is null
     or p_parameters_hex is null or length(p_parameters_hex) > 65536
     or length(p_parameters_hex) % 2 <> 0 or p_parameters_hex !~ '^[0-9a-f]*$'
     or p_parameters_digest is null or p_parameters_digest !~ '^[0-9a-f]{64}$' then
    return null;
  end if;
  v_parameters := pg_catalog.decode(p_parameters_hex,'hex');
  if pg_catalog.encode(extensions.digest(v_parameters,'sha256'),'hex') <> p_parameters_digest then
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
      policy_version,parameters_digest,parameters,created_at,expires_at)
    values (p_org,p_asset,p_enrollment,p_grant,v_caller,v_grant.capability,
      v_grant.policy_version,p_parameters_digest,v_parameters,v_now,p_expires_at)
    returning id into v_plan;
  return v_plan;
end;
$$;

create function public.sentinel_managed_create_plan(
  p_org uuid, p_asset uuid, p_enrollment uuid, p_grant uuid,
  p_parameters_hex text, p_parameters_digest text, p_expires_at timestamptz
) returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return sentinel_private.sentinel_managed_create_plan(p_org,p_asset,p_enrollment,p_grant,
    p_parameters_hex,p_parameters_digest,p_expires_at);
end;
$$;

revoke all on function
  sentinel_private.sentinel_managed_create_plan(uuid,uuid,uuid,uuid,text,text,timestamptz),
  public.sentinel_managed_create_plan(uuid,uuid,uuid,uuid,text,text,timestamptz)
  from public, anon, authenticated, service_role, sentinel_command_verifier, sentinel_enrollment_verifier;
grant execute on function
  sentinel_private.sentinel_managed_create_plan(uuid,uuid,uuid,uuid,text,text,timestamptz),
  public.sentinel_managed_create_plan(uuid,uuid,uuid,uuid,text,text,timestamptz)
  to authenticated;

comment on function public.sentinel_managed_create_plan(uuid,uuid,uuid,uuid,text,text,timestamptz) is
  'Authenticated inert managed-plan creation with exact operation parameters bound to their digest; never execution authority.';
