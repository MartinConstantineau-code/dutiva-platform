-- ADR-0037 migration 0029: immutable per-capability parameter definitions.
-- Exact bytes alone are not an operation. The first defined schema is the
-- disposable firewall laboratory's narrow loopback service-drop contract; it
-- remains inert planning/admission input, never production execution authority.

create table public.sentinel_managed_policy_definitions (
  capability text not null check (capability in (
    'host_firewall','disk_encryption','endpoint_protection','security_patch',
    'backup_protection','certificate_management','dns_filtering','endpoint_containment')),
  policy_version bigint not null check (policy_version > 0),
  parameter_format text not null check (parameter_format ~ '^[A-Z0-9][A-Z0-9_-]{7,127}$'),
  created_at timestamptz not null default now(),
  primary key (capability,policy_version)
);
alter table public.sentinel_managed_policy_definitions enable row level security;
revoke all on public.sentinel_managed_policy_definitions
  from public, anon, authenticated, service_role,
    sentinel_command_verifier, sentinel_receipt_verifier, sentinel_enrollment_verifier;

insert into public.sentinel_managed_policy_definitions
  (capability,policy_version,parameter_format)
values
  ('host_firewall',1,'DUTIVA-SENTINEL-HOST-FIREWALL-LOOPBACK-DROP-V1');

create function sentinel_private.sentinel_managed_policy_definition_immutable()
returns trigger language plpgsql as $$
begin
  raise exception 'managed policy definitions are immutable';
end $$;
create trigger sentinel_managed_policy_definitions_no_update
  before update or delete on public.sentinel_managed_policy_definitions
  for each row execute function sentinel_private.sentinel_managed_policy_definition_immutable();
create trigger sentinel_managed_policy_definitions_no_truncate
  before truncate on public.sentinel_managed_policy_definitions
  for each statement execute function sentinel_private.sentinel_managed_policy_definition_immutable();

-- Canonical typed parameter format: LF-delimited ASCII, fixed field order,
-- trailing LF, decimal ports without leading zeroes. This mirrors the
-- disposable laboratory's only validated operation: drop TCP service traffic
-- on loopback while keeping a distinct management port. PostgreSQL validates
-- exact bytes rather than parsing ambiguous duplicate-key JSON.
create function sentinel_private.sentinel_managed_parameters_valid(
  p_capability text, p_policy_version bigint, p_parameters bytea
) returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_format text;
  v_text text;
  v_lines text[];
  v_service integer;
  v_management integer;
begin
  if p_capability is null or p_policy_version is null or p_parameters is null then
    return false;
  end if;
  select d.parameter_format into v_format
    from public.sentinel_managed_policy_definitions d
   where d.capability=p_capability and d.policy_version=p_policy_version;
  if not found or v_format <> 'DUTIVA-SENTINEL-HOST-FIREWALL-LOOPBACK-DROP-V1' then
    return false;
  end if;
  begin
    v_text := pg_catalog.convert_from(p_parameters,'UTF8');
  exception when others then
    return false;
  end;
  v_lines := pg_catalog.string_to_array(v_text,pg_catalog.chr(10));
  if coalesce(pg_catalog.array_length(v_lines,1),0) <> 5
     or coalesce(v_lines[1],'') <> 'DUTIVA-SENTINEL-HOST-FIREWALL-V1'
     or coalesce(v_lines[2],'') <> 'loopback_service_drop'
     or coalesce(v_lines[3],'') !~ '^service_port=(0|[1-9][0-9]{0,4})$'
     or coalesce(v_lines[4],'') !~ '^management_port=(0|[1-9][0-9]{0,4})$'
     or coalesce(v_lines[5],'missing') <> '' then
    return false;
  end if;
  v_service := pg_catalog.substring(v_lines[3],14)::integer;
  v_management := pg_catalog.substring(v_lines[4],17)::integer;
  return v_service between 1 and 65535
     and v_management between 1 and 65535
     and v_service <> v_management;
end;
$$;

-- Existing exact-byte plans created before typing cannot be reinterpreted if
-- they do not conform. Refuse the migration instead of silently carrying
-- untyped authority forward. Fresh remediation chains have no rows here.
do $$
begin
  if exists (select 1 from public.sentinel_managed_plans p
    where not sentinel_private.sentinel_managed_parameters_valid(
      p.capability,p.policy_version,p.parameters)) then
    raise exception 'untyped managed plan parameters cannot be migrated';
  end if;
end $$;

create function sentinel_private.sentinel_managed_plan_parameters_typed()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  if not sentinel_private.sentinel_managed_parameters_valid(
    new.capability,new.policy_version,new.parameters) then
    raise exception 'managed plan parameters do not match their immutable policy definition';
  end if;
  return new;
end $$;
create trigger sentinel_managed_plans_parameters_typed
  before insert or update of capability,policy_version,parameters
  on public.sentinel_managed_plans
  for each row execute function sentinel_private.sentinel_managed_plan_parameters_typed();

create or replace function sentinel_private.sentinel_managed_issue_grant(
  p_org uuid, p_asset uuid, p_enrollment uuid, p_actor uuid,
  p_capability text, p_policy_version bigint, p_expires_at timestamptz
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_caller uuid := auth.uid();
  v_now timestamptz;
  v_enrollment public.sentinel_managed_enrollments%rowtype;
  v_grant uuid;
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
     or v_caller is null or p_org is null or p_asset is null
     or p_enrollment is null or p_actor is null or p_capability is null
     or p_capability not in ('host_firewall','disk_encryption','endpoint_protection',
       'security_patch','backup_protection','certificate_management','dns_filtering','endpoint_containment')
     or p_policy_version is null or p_policy_version <= 0 or p_expires_at is null
     or not exists (select 1 from public.sentinel_managed_policy_definitions d
       where d.capability=p_capability and d.policy_version=p_policy_version) then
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

  perform 1 from public.organization_members
    where organization_id=p_org
      and user_id in (v_caller,p_actor,v_enrollment.enrolled_by)
    order by user_id for share;
  if exists (select 1 from pg_catalog.unnest(array[v_caller,p_actor,v_enrollment.enrolled_by]) person(user_id)
    where not exists (select 1 from public.organization_members m
      where m.organization_id=p_org and m.user_id=person.user_id
        and m.role in ('owner','admin'))) then
    return null;
  end if;

  v_now := pg_catalog.clock_timestamp();
  if p_expires_at <= v_now or p_expires_at > v_now + interval '24 hours'
     or p_expires_at > v_enrollment.expires_at
     or exists (select 1 from public.sentinel_managed_enrollment_revocations
       where organization_id=p_org and enrollment_id=p_enrollment)
     or exists (select 1 from public.sentinel_managed_enrollments e
       where e.organization_id=p_org and e.asset_id=p_asset and e.id<>p_enrollment
         and e.expires_at>v_now and not exists (
           select 1 from public.sentinel_managed_enrollment_revocations r
            where r.organization_id=p_org and r.enrollment_id=e.id)) then
    return null;
  end if;

  insert into public.sentinel_managed_grants
    (organization_id,asset_id,enrollment_id,actor_id,granted_by,
      capability,policy_version,created_at,expires_at)
    values (p_org,p_asset,p_enrollment,p_actor,v_caller,p_capability,
      p_policy_version,v_now,p_expires_at)
    returning id into v_grant;
  return v_grant;
end;
$$;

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
            where r.organization_id=p_org and r.enrollment_id=e.id))
     or not sentinel_private.sentinel_managed_parameters_valid(
       v_grant.capability,v_grant.policy_version,v_parameters) then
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

revoke all on function sentinel_private.sentinel_managed_parameters_valid(text,bigint,bytea)
  from public, anon, authenticated, service_role,
    sentinel_command_verifier, sentinel_receipt_verifier, sentinel_enrollment_verifier;
revoke all on function sentinel_private.sentinel_managed_plan_parameters_typed()
  from public, anon, authenticated, service_role,
    sentinel_command_verifier, sentinel_receipt_verifier, sentinel_enrollment_verifier;
revoke all on function sentinel_private.sentinel_managed_policy_definition_immutable()
  from public, anon, authenticated, service_role,
    sentinel_command_verifier, sentinel_receipt_verifier, sentinel_enrollment_verifier;

comment on table public.sentinel_managed_policy_definitions is
  'ADR-0037 immutable inert policy registry; a definition validates parameter bytes but is not release or execution authority.';
