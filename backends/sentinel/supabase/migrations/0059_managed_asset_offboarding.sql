-- ADR-0037 migration 0059: explicit managed-asset offboarding evidence.
-- Offboarding is terminal database authority reduction: it archives the asset,
-- withdraws outstanding invitations, revokes its enrollments and prevents the
-- archive marker from being cleared. It does not prove device uninstall,
-- compromise recovery, network delivery, device stop/rollback, dispatch,
-- execution, data access or production connectivity. Actor attribution uses
-- membership-row identifiers, never auth user identifiers.

create table public.sentinel_managed_asset_offboardings (
  organization_id uuid not null,
  asset_id uuid not null,
  offboarded_by_membership uuid not null,
  created_at timestamptz not null default now(),
  primary key (organization_id, asset_id),
  foreign key (organization_id, asset_id)
    references public.sentinel_assets(organization_id, id) on delete cascade
);
alter table public.sentinel_managed_asset_offboardings enable row level security;
revoke all on table public.sentinel_managed_asset_offboardings
  from public, anon, authenticated, service_role,
    sentinel_command_verifier, sentinel_receipt_verifier, sentinel_enrollment_verifier,
    sentinel_dispatcher, sentinel_audit_exporter;

comment on table public.sentinel_managed_asset_offboardings is
  'ADR-0037 terminal managed-asset offboarding evidence; not device uninstall or execution proof.';

alter table public.sentinel_managed_audit_events
  drop constraint if exists sentinel_managed_audit_events_action_outcome;
alter table public.sentinel_managed_audit_events
  add constraint sentinel_managed_audit_events_action_outcome check (
    (action='begin_dispatch' and outcome in ('claimed','already_claimed','refused'))
    or (action='recheck_execution' and outcome in ('ready','refused'))
    or (action='dispatch_work' and outcome in ('returned','refused'))
    or (action='issue_grant' and outcome in ('issued','refused'))
    or (action='revoke_grant' and outcome in ('revoked','already_revoked','refused'))
    or (action='create_plan' and outcome in ('created','already_created','refused'))
    or (action='approve_plan' and outcome in ('approved','already_approved','refused'))
    or (action='withdraw_approval' and outcome in ('withdrawn','already_withdrawn','refused'))
    or (action='reserve_review' and outcome in ('reserved_for_review','already_reserved','refused'))
    or (action='set_execution_paused' and outcome in ('paused','already_paused','resumed','already_resumed','refused'))
    or (action='cancel_command' and outcome in ('cancelled','already_cancelled','refused'))
    or (action='record_receipt' and outcome in ('recorded','already_recorded','refused'))
    or (action='admit_command' and outcome in ('admitted','already_admitted','refused'))
    or (action='issue_invitation' and outcome in ('issued','refused'))
    or (action='withdraw_invitation' and outcome in ('withdrawn','already_withdrawn','refused'))
    or (action='issue_rotation_invitation' and outcome in ('issued','refused'))
    or (action='withdraw_rotation_invitation' and outcome in ('withdrawn','already_withdrawn','refused'))
    or (action='consume_invitation' and outcome in ('consumed','already_consumed','refused'))
    or (action='renew_enrollment' and outcome in ('renewed','already_renewed','refused'))
    or (action='rotate_enrollment_key' and outcome in ('rotated','already_rotated','refused'))
    or (action='revoke_enrollment' and outcome in ('revoked','already_revoked','refused'))
    or (action='erase_managed_authority' and outcome in ('applied'))
    or (action='anchor_export' and outcome in ('anchored'))
    or (action='offboard_asset' and outcome in ('offboarded','already_offboarded','refused'))
  );

create function sentinel_private.sentinel_managed_offboarding_archive_terminal()
returns trigger language plpgsql security definer set search_path=''
as $$
begin
  if old.archived_at is not null and new.archived_at is null
     and exists (
       select 1 from public.sentinel_managed_asset_offboardings o
        where o.organization_id=old.organization_id and o.asset_id=old.id
     ) then
    raise exception 'managed asset offboarding is terminal' using errcode='23514';
  end if;
  return new;
end;
$$;

create trigger sentinel_assets_offboarding_archive_terminal
  before update of archived_at on public.sentinel_assets
  for each row execute function sentinel_private.sentinel_managed_offboarding_archive_terminal();

revoke all on function sentinel_private.sentinel_managed_offboarding_archive_terminal()
  from public, anon, authenticated, service_role,
    sentinel_command_verifier, sentinel_receipt_verifier, sentinel_enrollment_verifier,
    sentinel_dispatcher, sentinel_audit_exporter;

create function sentinel_private.sentinel_managed_offboard_asset(
  p_org uuid,p_asset uuid
) returns boolean language plpgsql security definer set search_path=''
as $$
declare
  v_actor uuid := auth.uid();
  v_actor_membership uuid;
  v_actor_member_role text;
  v_actor_role text;
  v_detail jsonb;
  v_existing_offboarded_at timestamptz;
  v_offboarded_at timestamptz;
  v_outcome text;
  v_now timestamptz;
  v_enrollment_id uuid;
  v_invitation_ids uuid[];
  v_invitation_issuers uuid[];
  v_rotation_ids uuid[];
  v_rotation_issuers uuid[];
  v_index integer;
begin
  select id,role into v_actor_membership,v_actor_member_role from public.organization_members
    where organization_id=p_org and user_id=v_actor;
  v_actor_role := case
    when v_actor is null then 'unknown_caller'
    when v_actor_member_role in ('owner','admin') then 'tenant_admin'
    when v_actor_member_role='member' then 'tenant_member'
    else 'authenticated_caller' end;
  v_detail := pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
    'actor_membership_id',v_actor_membership::text,
    'target_organization_id',p_org::text,
    'target_asset_id',p_asset::text));
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
    or v_actor is null or not public.is_sentinel_admin(p_org) then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'offboard_asset','refused',v_actor_role,v_detail);
    return false;
  end if;
  perform 1 from public.organizations where id=p_org
    and deletion_requested_at is null for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'offboard_asset','refused',v_actor_role,v_detail);
    return false;
  end if;
  perform 1 from public.sentinel_assets where organization_id=p_org and id=p_asset
    and kind in ('host','device') for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'offboard_asset','refused',v_actor_role,v_detail);
    return false;
  end if;
  select id,role into v_actor_membership,v_actor_member_role from public.organization_members
    where organization_id=p_org and user_id=v_actor
    for share;
  v_actor_role := case
    when v_actor_member_role in ('owner','admin') then 'tenant_admin'
    when v_actor_member_role='member' then 'tenant_member'
    else 'authenticated_caller' end;
  if v_actor_membership is null or v_actor_member_role not in ('owner','admin') then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'offboard_asset','refused',v_actor_role,v_detail);
    return false;
  end if;
  v_detail := pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
    'actor_membership_id',v_actor_membership::text,
    'target_organization_id',p_org::text,
    'target_asset_id',p_asset::text));

  select created_at into v_existing_offboarded_at
    from public.sentinel_managed_asset_offboardings
    where organization_id=p_org and asset_id=p_asset;
  v_now := pg_catalog.clock_timestamp();
  if v_existing_offboarded_at is null then
    insert into public.sentinel_managed_asset_offboardings
      (organization_id,asset_id,offboarded_by_membership,created_at)
      values (p_org,p_asset,v_actor_membership,v_now)
      on conflict (organization_id,asset_id) do nothing
      returning created_at into v_offboarded_at;
    if v_offboarded_at is null then
      select created_at into v_offboarded_at
        from public.sentinel_managed_asset_offboardings
        where organization_id=p_org and asset_id=p_asset;
      v_outcome := 'already_offboarded';
    else
      v_outcome := 'offboarded';
    end if;
  else
    v_offboarded_at := v_existing_offboarded_at;
    v_outcome := 'already_offboarded';
  end if;

  update public.sentinel_assets
    set archived_at=coalesce(archived_at,v_now)
    where organization_id=p_org and id=p_asset;
  if not found then
    raise exception 'managed offboarding asset disappeared';
  end if;

  perform sentinel_private.sentinel_managed_action_audit(
    p_org,null,'offboard_asset',v_outcome,v_actor_role,
    v_detail || pg_catalog.jsonb_build_object(
      'evidence_asset_id',p_asset::text,
      'evidence_offboarded_at',v_offboarded_at::text));

  for v_enrollment_id in
    select e.id from public.sentinel_managed_enrollments e
      where e.organization_id=p_org and e.asset_id=p_asset
        and not exists (
          select 1 from public.sentinel_managed_enrollment_revocations r
           where r.organization_id=p_org and r.enrollment_id=e.id
        )
      order by e.created_at,e.id
  loop
    insert into public.sentinel_managed_enrollment_revocations
      (organization_id,asset_id,enrollment_id,revoked_by,created_at)
      values (p_org,p_asset,v_enrollment_id,v_actor,v_now)
      on conflict (organization_id,enrollment_id) do nothing;
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'revoke_enrollment','revoked',v_actor_role,
      v_detail || pg_catalog.jsonb_build_object(
        'target_enrollment_id',v_enrollment_id::text,
        'evidence_enrollment_id',v_enrollment_id::text,
        'evidence_revoked_at',v_now::text,
        'offboarded_asset_id',p_asset::text));
  end loop;

  select array_agg(i.id order by i.created_at,i.id),
    array_agg(m.id order by i.created_at,i.id)
    into v_invitation_ids,v_invitation_issuers
    from public.sentinel_managed_invitations i
    left join public.organization_members m
      on m.organization_id=i.organization_id and m.user_id=i.issued_by
    where i.organization_id=p_org and i.asset_id=p_asset
      and i.consumed_at is null and i.withdrawn_at is null;
  update public.sentinel_managed_invitations
    set withdrawn_at=v_now, withdrawn_by=v_actor
    where organization_id=p_org and asset_id=p_asset
      and consumed_at is null and withdrawn_at is null;
  if v_invitation_ids is not null then
    for v_index in 1..array_length(v_invitation_ids,1) loop
      perform sentinel_private.sentinel_managed_action_audit(
        p_org,null,'withdraw_invitation','withdrawn',v_actor_role,
        v_detail || pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
          'issuer_membership_id',v_invitation_issuers[v_index]::text,
          'target_invitation_id',v_invitation_ids[v_index]::text,
          'evidence_invitation_id',v_invitation_ids[v_index]::text,
          'evidence_withdrawn_at',v_now::text,
          'offboarded_asset_id',p_asset::text)));
    end loop;
  end if;

  select array_agg(i.id order by i.created_at,i.id),
    array_agg(m.id order by i.created_at,i.id)
    into v_rotation_ids,v_rotation_issuers
    from public.sentinel_managed_rotation_invitations i
    left join public.organization_members m
      on m.organization_id=i.organization_id and m.user_id=i.issued_by
    where i.organization_id=p_org and i.asset_id=p_asset
      and i.consumed_at is null and i.withdrawn_at is null;
  update public.sentinel_managed_rotation_invitations
    set withdrawn_at=v_now, withdrawn_by=v_actor
    where organization_id=p_org and asset_id=p_asset
      and consumed_at is null and withdrawn_at is null;
  if v_rotation_ids is not null then
    for v_index in 1..array_length(v_rotation_ids,1) loop
      perform sentinel_private.sentinel_managed_action_audit(
        p_org,null,'withdraw_rotation_invitation','withdrawn',v_actor_role,
        v_detail || pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
          'issuer_membership_id',v_rotation_issuers[v_index]::text,
          'target_invitation_id',v_rotation_ids[v_index]::text,
          'evidence_invitation_id',v_rotation_ids[v_index]::text,
          'evidence_withdrawn_at',v_now::text,
          'offboarded_asset_id',p_asset::text)));
    end loop;
  end if;
  return true;
end $$;

revoke all on function sentinel_private.sentinel_managed_offboard_asset(uuid,uuid)
  from public,anon,authenticated,service_role;
grant execute on function sentinel_private.sentinel_managed_offboard_asset(uuid,uuid) to authenticated;

create function public.sentinel_managed_offboard_asset(p_org uuid,p_asset uuid)
returns boolean language plpgsql security invoker set search_path=''
as $$
begin
  return sentinel_private.sentinel_managed_offboard_asset(p_org,p_asset);
end;
$$;

revoke all on function public.sentinel_managed_offboard_asset(uuid,uuid)
  from public,anon,authenticated,service_role;
grant execute on function public.sentinel_managed_offboard_asset(uuid,uuid) to authenticated;

comment on function public.sentinel_managed_offboard_asset(uuid,uuid) is
  'ADR-0037 authenticated terminal managed-asset database offboarding evidence; not device uninstall or execution proof.';
