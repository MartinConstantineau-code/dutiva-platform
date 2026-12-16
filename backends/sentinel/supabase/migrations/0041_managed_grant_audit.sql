-- ADR-0037 migration 0041: tenant-admin grant action audit. These rows record
-- accepted and refused grant administration in the same append-only evidence
-- chain as dispatcher actions. They are evidence only; they do not authorize
-- dispatch, prove network delivery, device execution, device stop/rollback,
-- data access or production connectivity. Actor references are membership-row
-- identifiers, never auth user identifiers, so the immutable evidence does not
-- duplicate a direct person identifier.

alter table public.sentinel_managed_audit_events
  drop constraint if exists sentinel_managed_audit_events_check;
alter table public.sentinel_managed_audit_events
  add constraint sentinel_managed_audit_events_action_outcome check (
    (action='begin_dispatch' and outcome in ('claimed','already_claimed','refused'))
    or (action='recheck_execution' and outcome in ('ready','refused'))
    or (action='dispatch_work' and outcome in ('returned','refused'))
    or (action='issue_grant' and outcome in ('issued','refused'))
    or (action='revoke_grant' and outcome in ('revoked','already_revoked','refused'))
  );

create function sentinel_private.sentinel_managed_grant_audit(
  p_org uuid,
  p_action text,
  p_outcome text,
  p_actor_role text,
  p_caller_membership uuid,
  p_subject_membership uuid,
  p_asset uuid,
  p_enrollment uuid,
  p_grant uuid,
  p_capability text,
  p_policy_version bigint,
  p_evidence_grant uuid
) returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_detail jsonb;
begin
  if p_org is null or not exists (
    select 1 from public.organizations where id=p_org
  ) then
    return;
  end if;
  v_detail := pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
    'actor_membership_id',p_caller_membership::text,
    'subject_membership_id',p_subject_membership::text,
    'target_asset_id',p_asset::text,
    'target_enrollment_id',p_enrollment::text,
    'target_grant_id',p_grant::text,
    'policy_capability',p_capability,
    'policy_version',p_policy_version,
    'evidence_grant_id',p_evidence_grant::text
  ));
  perform sentinel_private.sentinel_managed_audit_append(
    p_org,null,p_action,p_outcome,p_actor_role,v_detail);
end;
$$;

revoke all on function sentinel_private.sentinel_managed_grant_audit(
  uuid,text,text,text,uuid,uuid,uuid,uuid,uuid,text,bigint,uuid)
  from public, anon, authenticated, service_role, sentinel_audit_exporter,
    sentinel_dispatcher, sentinel_command_verifier, sentinel_receipt_verifier,
    sentinel_enrollment_verifier;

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
  v_caller_membership uuid;
  v_caller_member_role text;
  v_actor_role text;
  v_subject_membership uuid;
begin
  select id,role into v_caller_membership,v_caller_member_role from public.organization_members
    where organization_id=p_org and user_id=v_caller;
  v_actor_role := case
    when v_caller is null then 'unknown_caller'
    when v_caller_member_role in ('owner','admin') then 'tenant_admin'
    when v_caller_member_role='member' then 'tenant_member'
    else 'authenticated_caller' end;
  select id into v_subject_membership from public.organization_members
    where organization_id=p_org and user_id=p_actor;

  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
     or v_caller is null or p_org is null or p_asset is null
     or p_enrollment is null or p_actor is null or p_capability is null
     or p_capability not in ('host_firewall','disk_encryption','endpoint_protection',
       'security_patch','backup_protection','certificate_management','dns_filtering','endpoint_containment')
     or p_policy_version is null or p_policy_version <= 0 or p_expires_at is null
     or not exists (select 1 from public.sentinel_managed_policy_definitions d
       where d.capability=p_capability and d.policy_version=p_policy_version) then
    perform sentinel_private.sentinel_managed_grant_audit(
      p_org,'issue_grant','refused',v_actor_role,v_caller_membership,v_subject_membership,
      p_asset,p_enrollment,null,p_capability,p_policy_version,null);
    return null;
  end if;
  if not exists (select 1 from public.organization_members
    where organization_id=p_org and user_id=v_caller and role in ('owner','admin')) then
    perform sentinel_private.sentinel_managed_grant_audit(
      p_org,'issue_grant','refused',v_actor_role,v_caller_membership,v_subject_membership,
      p_asset,p_enrollment,null,p_capability,p_policy_version,null);
    return null;
  end if;

  perform 1 from public.organizations where id=p_org
    and deletion_requested_at is null for update;
  if not found then
    perform sentinel_private.sentinel_managed_grant_audit(
      p_org,'issue_grant','refused',v_actor_role,v_caller_membership,v_subject_membership,
      p_asset,p_enrollment,null,p_capability,p_policy_version,null);
    return null;
  end if;
  perform 1 from public.sentinel_assets
    where organization_id=p_org and id=p_asset and archived_at is null
      and kind in ('host','device') for update;
  if not found then
    perform sentinel_private.sentinel_managed_grant_audit(
      p_org,'issue_grant','refused',v_actor_role,v_caller_membership,v_subject_membership,
      p_asset,p_enrollment,null,p_capability,p_policy_version,null);
    return null;
  end if;
  select * into v_enrollment from public.sentinel_managed_enrollments
    where organization_id=p_org and asset_id=p_asset and id=p_enrollment for update;
  if not found then
    perform sentinel_private.sentinel_managed_grant_audit(
      p_org,'issue_grant','refused',v_actor_role,v_caller_membership,v_subject_membership,
      p_asset,p_enrollment,null,p_capability,p_policy_version,null);
    return null;
  end if;

  perform 1 from public.organization_members
    where organization_id=p_org
      and user_id in (v_caller,p_actor,v_enrollment.enrolled_by)
    order by user_id for share;
  if exists (select 1 from pg_catalog.unnest(array[v_caller,p_actor,v_enrollment.enrolled_by]) person(user_id)
    where not exists (select 1 from public.organization_members m
      where m.organization_id=p_org and m.user_id=person.user_id
        and m.role in ('owner','admin'))) then
    perform sentinel_private.sentinel_managed_grant_audit(
      p_org,'issue_grant','refused',v_actor_role,v_caller_membership,v_subject_membership,
      p_asset,p_enrollment,null,p_capability,p_policy_version,null);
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
    perform sentinel_private.sentinel_managed_grant_audit(
      p_org,'issue_grant','refused',v_actor_role,v_caller_membership,v_subject_membership,
      p_asset,p_enrollment,null,p_capability,p_policy_version,null);
    return null;
  end if;

  insert into public.sentinel_managed_grants
    (organization_id,asset_id,enrollment_id,actor_id,granted_by,
      capability,policy_version,created_at,expires_at)
    values (p_org,p_asset,p_enrollment,p_actor,v_caller,p_capability,
      p_policy_version,v_now,p_expires_at)
    returning id into v_grant;
  perform sentinel_private.sentinel_managed_grant_audit(
    p_org,'issue_grant','issued',v_actor_role,v_caller_membership,v_subject_membership,
    p_asset,p_enrollment,v_grant,p_capability,p_policy_version,v_grant);
  return v_grant;
end;
$$;

create or replace function sentinel_private.sentinel_managed_revoke_grant(
  p_org uuid, p_grant uuid
) returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_caller uuid := auth.uid();
  v_grant public.sentinel_managed_grants%rowtype;
  v_caller_membership uuid;
  v_caller_member_role text;
  v_actor_role text;
  v_subject_membership uuid;
  v_revoked boolean;
begin
  select id,role into v_caller_membership,v_caller_member_role from public.organization_members
    where organization_id=p_org and user_id=v_caller;
  v_actor_role := case
    when v_caller is null then 'unknown_caller'
    when v_caller_member_role in ('owner','admin') then 'tenant_admin'
    when v_caller_member_role='member' then 'tenant_member'
    else 'authenticated_caller' end;

  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
     or v_caller is null or p_org is null or p_grant is null then
    perform sentinel_private.sentinel_managed_grant_audit(
      p_org,'revoke_grant','refused',v_actor_role,v_caller_membership,null,
      null,null,p_grant,null,null,null);
    return false;
  end if;
  if not exists (select 1 from public.organization_members
    where organization_id=p_org and user_id=v_caller and role in ('owner','admin')) then
    perform sentinel_private.sentinel_managed_grant_audit(
      p_org,'revoke_grant','refused',v_actor_role,v_caller_membership,null,
      null,null,p_grant,null,null,null);
    return false;
  end if;
  -- Revocation remains available for an archived asset or organization
  -- pending deletion. It cannot reopen or enable anything.
  perform 1 from public.organizations where id=p_org for update;
  if not found then
    perform sentinel_private.sentinel_managed_grant_audit(
      p_org,'revoke_grant','refused',v_actor_role,v_caller_membership,null,
      null,null,p_grant,null,null,null);
    return false;
  end if;
  select * into v_grant from public.sentinel_managed_grants
    where organization_id=p_org and id=p_grant;
  if not found then
    perform sentinel_private.sentinel_managed_grant_audit(
      p_org,'revoke_grant','refused',v_actor_role,v_caller_membership,null,
      null,null,p_grant,null,null,null);
    return false;
  end if;
  select id into v_subject_membership from public.organization_members
    where organization_id=p_org and user_id=v_grant.actor_id;
  perform 1 from public.sentinel_assets
    where organization_id=p_org and id=v_grant.asset_id for update;
  if not found then
    perform sentinel_private.sentinel_managed_grant_audit(
      p_org,'revoke_grant','refused',v_actor_role,v_caller_membership,v_subject_membership,
      v_grant.asset_id,v_grant.enrollment_id,p_grant,v_grant.capability,v_grant.policy_version,null);
    return false;
  end if;
  perform 1 from public.sentinel_managed_enrollments
    where organization_id=p_org and asset_id=v_grant.asset_id
      and id=v_grant.enrollment_id for update;
  if not found then
    perform sentinel_private.sentinel_managed_grant_audit(
      p_org,'revoke_grant','refused',v_actor_role,v_caller_membership,v_subject_membership,
      v_grant.asset_id,v_grant.enrollment_id,p_grant,v_grant.capability,v_grant.policy_version,null);
    return false;
  end if;
  perform 1 from public.sentinel_managed_grants
    where organization_id=p_org and id=p_grant and asset_id=v_grant.asset_id
      and enrollment_id=v_grant.enrollment_id for update;
  if not found then
    perform sentinel_private.sentinel_managed_grant_audit(
      p_org,'revoke_grant','refused',v_actor_role,v_caller_membership,v_subject_membership,
      v_grant.asset_id,v_grant.enrollment_id,p_grant,v_grant.capability,v_grant.policy_version,null);
    return false;
  end if;
  perform 1 from public.organization_members
    where organization_id=p_org and user_id=v_caller
      and role in ('owner','admin') for share;
  if not found then
    perform sentinel_private.sentinel_managed_grant_audit(
      p_org,'revoke_grant','refused',v_actor_role,v_caller_membership,v_subject_membership,
      v_grant.asset_id,v_grant.enrollment_id,p_grant,v_grant.capability,v_grant.policy_version,null);
    return false;
  end if;

  insert into public.sentinel_managed_grant_revocations
    (organization_id,asset_id,enrollment_id,grant_id,revoked_by)
    values (p_org,v_grant.asset_id,v_grant.enrollment_id,p_grant,v_caller)
    on conflict (organization_id,grant_id) do nothing
    returning true into v_revoked;
  perform sentinel_private.sentinel_managed_grant_audit(
    p_org,'revoke_grant',case when v_revoked then 'revoked' else 'already_revoked' end,
    v_actor_role,v_caller_membership,v_subject_membership,v_grant.asset_id,v_grant.enrollment_id,
    p_grant,v_grant.capability,v_grant.policy_version,p_grant);
  -- Idempotent: already revoked is also a success, not a second authority change.
  return true;
end;
$$;

-- Export both the decoded detail object and PostgreSQL's exact jsonb text.
-- The hash preimage uses the latter; object re-serialization by another JSON
-- library is not a canonical verification substitute.
create or replace function sentinel_private.sentinel_managed_audit_export_rows(
  p_org uuid,p_after_sequence bigint,p_limit integer
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare
  v_after bigint := coalesce(p_after_sequence,0);
  v_limit integer := coalesce(p_limit,100);
  v_rows jsonb;
  v_next bigint;
  v_has_more boolean;
begin
  if p_org is null or v_after<0 or v_limit<1 or v_limit>100 then
    return null;
  end if;

  with page as (
    select *
      from public.sentinel_managed_audit_events
     where organization_id=p_org and sequence>v_after
     order by sequence
     limit v_limit
  )
  select coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
           'sequence',page.sequence,
           'id',page.id::text,
           'organization_id',page.organization_id::text,
           'command_id',page.command_id::text,
           'action',page.action,
           'outcome',page.outcome,
           'actor_role',page.actor_role,
           'detail',page.detail,
           'detail_text',page.detail::text,
           'created_at_epoch_microseconds',
             pg_catalog.floor(extract(epoch from page.created_at) * 1000000)::bigint,
           'previous_hash',page.previous_hash,
           'row_hash',page.row_hash
         ) order by page.sequence),'[]'::jsonb),
         pg_catalog.max(page.sequence)
    into v_rows,v_next
    from page;

  v_next := coalesce(v_next,v_after);
  select exists(
    select 1 from public.sentinel_managed_audit_events
     where organization_id=p_org and sequence>v_next
  ) into v_has_more;

  return pg_catalog.jsonb_build_object(
    'export_version',1,
    'hash_domain','DUTIVA-SENTINEL-MANAGED-AUDIT-V1',
    'organization_id',p_org::text,
    'after_sequence',v_after,
    'limit',v_limit,
    'next_after_sequence',v_next,
    'has_more',v_has_more,
    'rows',v_rows
  );
end;
$$;
