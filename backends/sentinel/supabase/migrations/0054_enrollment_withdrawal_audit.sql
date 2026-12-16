-- ADR-0037 migration 0054: enrollment-withdrawal audit. These rows record
-- accepted, idempotent and refused enrollment administration as evidence only.
-- Withdrawal reduces future database authority; it does not prove device
-- uninstall, compromise recovery, network delivery, device stop/rollback,
-- dispatch, execution, data access or production connectivity. Outstanding
-- invitation withdrawals caused by the same transaction are audited as
-- invitation evidence as well. Actor and issuer references are membership-row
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
  );

create or replace function sentinel_private.sentinel_managed_revoke_enrollment(
  p_org uuid,p_asset uuid,p_enrollment uuid
) returns boolean language plpgsql security definer set search_path=''
as $$
declare
  v_actor uuid := auth.uid();
  v_actor_membership uuid;
  v_actor_member_role text;
  v_actor_role text;
  v_detail jsonb;
  v_existing_revoked_at timestamptz;
  v_revoked_at timestamptz;
  v_outcome text;
  v_now timestamptz;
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
    'target_asset_id',p_asset::text,
    'target_enrollment_id',p_enrollment::text));
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
    or v_actor is null or not public.is_sentinel_admin(p_org) then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'revoke_enrollment','refused',v_actor_role,v_detail);
    return false;
  end if;
  perform 1 from public.organizations where id=p_org for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'revoke_enrollment','refused',v_actor_role,v_detail);
    return false;
  end if;
  perform 1 from public.sentinel_assets where organization_id=p_org and id=p_asset for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'revoke_enrollment','refused',v_actor_role,v_detail);
    return false;
  end if;
  perform 1 from public.sentinel_managed_enrollments
    where organization_id=p_org and asset_id=p_asset and id=p_enrollment for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'revoke_enrollment','refused',v_actor_role,v_detail);
    return false;
  end if;
  perform 1 from public.organization_members where organization_id=p_org and user_id=v_actor
    and role in ('owner','admin') for share;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'revoke_enrollment','refused',v_actor_role,v_detail);
    return false;
  end if;

  select created_at into v_existing_revoked_at
    from public.sentinel_managed_enrollment_revocations
    where organization_id=p_org and enrollment_id=p_enrollment;
  v_now := pg_catalog.clock_timestamp();
  if v_existing_revoked_at is null then
    insert into public.sentinel_managed_enrollment_revocations
      (organization_id,asset_id,enrollment_id,revoked_by,created_at)
      values (p_org,p_asset,p_enrollment,v_actor,v_now)
      on conflict (organization_id,enrollment_id) do nothing
      returning created_at into v_revoked_at;
    if v_revoked_at is null then
      select created_at into v_revoked_at
        from public.sentinel_managed_enrollment_revocations
        where organization_id=p_org and enrollment_id=p_enrollment;
      v_outcome := 'already_revoked';
    else
      v_outcome := 'revoked';
    end if;
  else
    v_revoked_at := v_existing_revoked_at;
    v_outcome := 'already_revoked';
  end if;

  perform sentinel_private.sentinel_managed_action_audit(
    p_org,null,'revoke_enrollment',v_outcome,v_actor_role,
    v_detail || pg_catalog.jsonb_build_object(
      'evidence_enrollment_id',p_enrollment::text,
      'evidence_revoked_at',v_revoked_at::text));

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
          'revoked_enrollment_id',p_enrollment::text)));
    end loop;
  end if;

  select array_agg(i.id order by i.created_at,i.id),
    array_agg(m.id order by i.created_at,i.id)
    into v_rotation_ids,v_rotation_issuers
    from public.sentinel_managed_rotation_invitations i
    left join public.organization_members m
      on m.organization_id=i.organization_id and m.user_id=i.issued_by
    where i.organization_id=p_org and i.asset_id=p_asset and i.enrollment_id=p_enrollment
      and i.consumed_at is null and i.withdrawn_at is null;
  update public.sentinel_managed_rotation_invitations
    set withdrawn_at=v_now, withdrawn_by=v_actor
    where organization_id=p_org and asset_id=p_asset and enrollment_id=p_enrollment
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
          'revoked_enrollment_id',p_enrollment::text)));
    end loop;
  end if;
  return true;
end $$;
