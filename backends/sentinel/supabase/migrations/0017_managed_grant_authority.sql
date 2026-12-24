-- ADR-0037 migration 0017: authenticated individual management grants.
-- Requires 0015 and 0016. No enrollment, command admission or execution.
-- Validate in disposable PostgreSQL before any backend integration.

-- Authenticated callers use these explicit definer-owned functions; neither
-- clients nor the ordinary service role may directly append grant records.
revoke insert on public.sentinel_managed_grants,
  public.sentinel_managed_grant_revocations from service_role;

create function sentinel_private.sentinel_managed_issue_grant(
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
     or p_policy_version is null or p_policy_version <= 0 or p_expires_at is null then
    return null;
  end if;
  -- Early check avoids taking an organization lock for a nonmember.
  -- The membership rows are checked again under lock before the write.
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

create function sentinel_private.sentinel_managed_revoke_grant(
  p_org uuid, p_grant uuid
) returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_caller uuid := auth.uid();
  v_grant public.sentinel_managed_grants%rowtype;
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
     or v_caller is null or p_org is null or p_grant is null then return false; end if;
  if not exists (select 1 from public.organization_members
    where organization_id=p_org and user_id=v_caller and role in ('owner','admin')) then
    return false;
  end if;
  -- Revocation remains available for an archived asset or organization
  -- pending deletion. It cannot reopen or enable anything.
  perform 1 from public.organizations where id=p_org for update;
  if not found then return false; end if;
  select * into v_grant from public.sentinel_managed_grants
    where organization_id=p_org and id=p_grant;
  if not found then return false; end if;
  perform 1 from public.sentinel_assets
    where organization_id=p_org and id=v_grant.asset_id for update;
  if not found then return false; end if;
  perform 1 from public.sentinel_managed_enrollments
    where organization_id=p_org and asset_id=v_grant.asset_id
      and id=v_grant.enrollment_id for update;
  if not found then return false; end if;
  perform 1 from public.sentinel_managed_grants
    where organization_id=p_org and id=p_grant and asset_id=v_grant.asset_id
      and enrollment_id=v_grant.enrollment_id for update;
  if not found then return false; end if;
  perform 1 from public.organization_members
    where organization_id=p_org and user_id=v_caller
      and role in ('owner','admin') for share;
  if not found then return false; end if;

  insert into public.sentinel_managed_grant_revocations
    (organization_id,asset_id,enrollment_id,grant_id,revoked_by)
    values (p_org,v_grant.asset_id,v_grant.enrollment_id,p_grant,v_caller)
    on conflict (organization_id,grant_id) do nothing;
  -- Idempotent: already revoked is also a success, not a second event.
  return true;
end;
$$;

revoke all on function sentinel_private.sentinel_managed_issue_grant(uuid,uuid,uuid,uuid,text,bigint,timestamptz),
  sentinel_private.sentinel_managed_revoke_grant(uuid,uuid) from public, anon, authenticated, service_role;
grant execute on function sentinel_private.sentinel_managed_issue_grant(uuid,uuid,uuid,uuid,text,bigint,timestamptz),
  sentinel_private.sentinel_managed_revoke_grant(uuid,uuid) to authenticated;

create function public.sentinel_managed_issue_grant(
  p_org uuid, p_asset uuid, p_enrollment uuid, p_actor uuid,
  p_capability text, p_policy_version bigint, p_expires_at timestamptz
) returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return sentinel_private.sentinel_managed_issue_grant(p_org,p_asset,p_enrollment,p_actor,
    p_capability,p_policy_version,p_expires_at);
end;
$$;

create function public.sentinel_managed_revoke_grant(
  p_org uuid, p_grant uuid
) returns boolean
language plpgsql
security invoker
set search_path = ''
as $$
begin
  return sentinel_private.sentinel_managed_revoke_grant(p_org,p_grant);
end;
$$;

revoke all on function public.sentinel_managed_issue_grant(uuid,uuid,uuid,uuid,text,bigint,timestamptz),
  public.sentinel_managed_revoke_grant(uuid,uuid) from public, anon, authenticated, service_role;
grant execute on function public.sentinel_managed_issue_grant(uuid,uuid,uuid,uuid,text,bigint,timestamptz),
  public.sentinel_managed_revoke_grant(uuid,uuid) to authenticated;
comment on function public.sentinel_managed_issue_grant(uuid,uuid,uuid,uuid,text,bigint,timestamptz) is
  'Individual scoped grant record; never an execution approval or proof of enrollment.';
