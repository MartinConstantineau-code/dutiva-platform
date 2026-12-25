-- ADR-0037 migration 0050: enrollment and rotation-invitation audit. These
-- rows record accepted, idempotent and refused invitation administration as
-- evidence only. They do not prove enrollment proof validation, device
-- possession, key rotation, dispatch, execution, device stop/rollback, data
-- access or production connectivity. Invitation secrets and token digests are
-- never copied into audit detail; actor and issuer references are
-- membership-row identifiers, never auth user identifiers.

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
  );

-- Replacement invitations still cancel older outstanding invitations. The
-- withdrawal rows are audited with the replacing invitation as evidence; the
-- plaintext invitation secret is returned once and never enters audit detail.
create or replace function sentinel_private.sentinel_managed_invite(p_org uuid,p_asset uuid)
returns jsonb language plpgsql security definer set search_path=''
as $$
declare
  v_actor uuid := auth.uid();
  v_actor_membership uuid;
  v_actor_member_role text;
  v_actor_role text;
  v_token text;
  v_id uuid;
  v_now timestamptz;
  v_detail jsonb;
  v_replaced_ids uuid[];
  v_replaced_issuer_memberships uuid[];
  v_replaced_index integer;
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
      p_org,null,'issue_invitation','refused',v_actor_role,v_detail);
    return null;
  end if;
  perform 1 from public.organizations where id=p_org
    and deletion_requested_at is null for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'issue_invitation','refused',v_actor_role,v_detail);
    return null;
  end if;
  perform 1 from public.sentinel_assets where organization_id=p_org and id=p_asset
    and kind in ('host','device') and archived_at is null for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'issue_invitation','refused',v_actor_role,v_detail);
    return null;
  end if;
  select id into v_actor_membership from public.organization_members
    where organization_id=p_org and user_id=v_actor and role in ('owner','admin')
    for share;
  if v_actor_membership is null then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'issue_invitation','refused',v_actor_role,v_detail);
    return null;
  end if;
  v_now := pg_catalog.clock_timestamp();
  select array_agg(i.id order by i.created_at,i.id),
    array_agg(m.id order by i.created_at,i.id)
    into v_replaced_ids,v_replaced_issuer_memberships
    from public.sentinel_managed_invitations i
    left join public.organization_members m
      on m.organization_id=i.organization_id and m.user_id=i.issued_by
    where i.organization_id=p_org and i.asset_id=p_asset
      and i.consumed_at is null and i.withdrawn_at is null;
  update public.sentinel_managed_invitations set withdrawn_at=v_now, withdrawn_by=v_actor
    where organization_id=p_org and asset_id=p_asset
      and consumed_at is null and withdrawn_at is null;
  v_token := pg_catalog.encode(extensions.gen_random_bytes(32),'hex');
  insert into public.sentinel_managed_invitations
    (organization_id,asset_id,issued_by,token_digest,created_at,expires_at)
    values (p_org,p_asset,v_actor,pg_catalog.encode(extensions.digest(
      pg_catalog.convert_to(v_token,'UTF8'),'sha256'),'hex'),v_now,v_now+interval '10 minutes')
    returning id into v_id;
  if v_replaced_ids is not null then
    for v_replaced_index in 1..array_length(v_replaced_ids,1) loop
      perform sentinel_private.sentinel_managed_action_audit(
        p_org,null,'withdraw_invitation','withdrawn',v_actor_role,
        v_detail || pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
          'issuer_membership_id',v_replaced_issuer_memberships[v_replaced_index]::text,
          'target_invitation_id',v_replaced_ids[v_replaced_index]::text,
          'evidence_invitation_id',v_replaced_ids[v_replaced_index]::text,
          'evidence_withdrawn_at',v_now::text,
          'superseded_by_invitation_id',v_id::text)));
    end loop;
  end if;
  perform sentinel_private.sentinel_managed_action_audit(
    p_org,null,'issue_invitation','issued',v_actor_role,
    v_detail || pg_catalog.jsonb_build_object(
      'target_invitation_id',v_id::text,
      'evidence_invitation_id',v_id::text,
      'evidence_issued_at',v_now::text,
      'evidence_expires_at',(v_now+interval '10 minutes')::text));
  return pg_catalog.jsonb_build_object('invitation',v_id,'token',v_token);
end $$;

create or replace function sentinel_private.sentinel_managed_invite_rotation(
  p_org uuid,p_asset uuid,p_enrollment uuid
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare
  v_actor uuid := auth.uid();
  v_actor_membership uuid;
  v_actor_member_role text;
  v_actor_role text;
  v_token text;
  v_id uuid;
  v_now timestamptz;
  v_detail jsonb;
  v_replaced_ids uuid[];
  v_replaced_issuer_memberships uuid[];
  v_replaced_index integer;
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
      p_org,null,'issue_rotation_invitation','refused',v_actor_role,v_detail);
    return null;
  end if;
  perform 1 from public.organizations where id=p_org
    and deletion_requested_at is null for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'issue_rotation_invitation','refused',v_actor_role,v_detail);
    return null;
  end if;
  perform 1 from public.sentinel_assets where organization_id=p_org and id=p_asset
    and kind in ('host','device') and archived_at is null for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'issue_rotation_invitation','refused',v_actor_role,v_detail);
    return null;
  end if;
  perform 1 from public.sentinel_managed_enrollments
    where organization_id=p_org and asset_id=p_asset and id=p_enrollment
      and expires_at>pg_catalog.clock_timestamp() for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'issue_rotation_invitation','refused',v_actor_role,v_detail);
    return null;
  end if;
  if exists (select 1 from public.sentinel_managed_enrollment_revocations r
    where r.organization_id=p_org and r.enrollment_id=p_enrollment) then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'issue_rotation_invitation','refused',v_actor_role,v_detail);
    return null;
  end if;
  select id into v_actor_membership from public.organization_members
    where organization_id=p_org and user_id=v_actor and role in ('owner','admin')
    for share;
  if v_actor_membership is null then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'issue_rotation_invitation','refused',v_actor_role,v_detail);
    return null;
  end if;
  v_now := pg_catalog.clock_timestamp();
  select array_agg(i.id order by i.created_at,i.id),
    array_agg(m.id order by i.created_at,i.id)
    into v_replaced_ids,v_replaced_issuer_memberships
    from public.sentinel_managed_rotation_invitations i
    left join public.organization_members m
      on m.organization_id=i.organization_id and m.user_id=i.issued_by
    where i.organization_id=p_org and i.asset_id=p_asset and i.enrollment_id=p_enrollment
      and i.consumed_at is null and i.withdrawn_at is null;
  update public.sentinel_managed_rotation_invitations set withdrawn_at=v_now, withdrawn_by=v_actor
    where organization_id=p_org and asset_id=p_asset and enrollment_id=p_enrollment
      and consumed_at is null and withdrawn_at is null;
  v_token := pg_catalog.encode(extensions.gen_random_bytes(32),'hex');
  insert into public.sentinel_managed_rotation_invitations
    (organization_id,asset_id,enrollment_id,issued_by,token_digest,created_at,expires_at)
    values (p_org,p_asset,p_enrollment,v_actor,pg_catalog.encode(extensions.digest(
      pg_catalog.convert_to(v_token,'UTF8'),'sha256'),'hex'),v_now,v_now+interval '10 minutes')
    returning id into v_id;
  if v_replaced_ids is not null then
    for v_replaced_index in 1..array_length(v_replaced_ids,1) loop
      perform sentinel_private.sentinel_managed_action_audit(
        p_org,null,'withdraw_rotation_invitation','withdrawn',v_actor_role,
        v_detail || pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
          'issuer_membership_id',v_replaced_issuer_memberships[v_replaced_index]::text,
          'target_invitation_id',v_replaced_ids[v_replaced_index]::text,
          'evidence_invitation_id',v_replaced_ids[v_replaced_index]::text,
          'evidence_withdrawn_at',v_now::text,
          'superseded_by_invitation_id',v_id::text)));
    end loop;
  end if;
  perform sentinel_private.sentinel_managed_action_audit(
    p_org,null,'issue_rotation_invitation','issued',v_actor_role,
    v_detail || pg_catalog.jsonb_build_object(
      'target_invitation_id',v_id::text,
      'evidence_invitation_id',v_id::text,
      'evidence_issued_at',v_now::text,
      'evidence_expires_at',(v_now+interval '10 minutes')::text));
  return pg_catalog.jsonb_build_object('invitation',v_id,'token',v_token);
end $$;

create or replace function sentinel_private.sentinel_managed_withdraw_invitation(
  p_org uuid,p_asset uuid,p_invitation uuid
) returns boolean language plpgsql security definer set search_path=''
as $$
declare
  v_actor uuid := auth.uid();
  v_actor_membership uuid;
  v_actor_member_role text;
  v_actor_role text;
  v_issuer_membership uuid;
  v_invitation public.sentinel_managed_invitations%rowtype;
  v_detail jsonb;
  v_now timestamptz;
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
    'target_invitation_id',p_invitation::text));
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
    or v_actor is null or not public.is_sentinel_admin(p_org) then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'withdraw_invitation','refused',v_actor_role,v_detail);
    return false;
  end if;
  perform 1 from public.organizations where id=p_org for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'withdraw_invitation','refused',v_actor_role,v_detail);
    return false;
  end if;
  perform 1 from public.sentinel_assets where organization_id=p_org and id=p_asset for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'withdraw_invitation','refused',v_actor_role,v_detail);
    return false;
  end if;
  select id into v_actor_membership from public.organization_members
    where organization_id=p_org and user_id=v_actor and role in ('owner','admin')
    for share;
  if v_actor_membership is null then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'withdraw_invitation','refused',v_actor_role,v_detail);
    return false;
  end if;
  select * into v_invitation from public.sentinel_managed_invitations
    where organization_id=p_org and asset_id=p_asset and id=p_invitation for update;
  if not found or v_invitation.consumed_at is not null then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'withdraw_invitation','refused',v_actor_role,v_detail);
    return false;
  end if;
  select id into v_issuer_membership from public.organization_members
    where organization_id=p_org and user_id=v_invitation.issued_by;
  v_detail := v_detail || pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
    'issuer_membership_id',v_issuer_membership::text,
    'invitation_created_at',v_invitation.created_at::text,
    'invitation_expires_at',v_invitation.expires_at::text));
  if v_invitation.withdrawn_at is not null then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'withdraw_invitation','already_withdrawn',v_actor_role,
      v_detail || pg_catalog.jsonb_build_object(
        'evidence_invitation_id',v_invitation.id::text,
        'evidence_withdrawn_at',v_invitation.withdrawn_at::text));
    return true;
  end if;
  v_now := pg_catalog.clock_timestamp();
  update public.sentinel_managed_invitations
    set withdrawn_at=v_now, withdrawn_by=v_actor
    where organization_id=p_org and asset_id=p_asset and id=p_invitation
      and withdrawn_at is null;
  perform sentinel_private.sentinel_managed_action_audit(
    p_org,null,'withdraw_invitation','withdrawn',v_actor_role,
    v_detail || pg_catalog.jsonb_build_object(
      'evidence_invitation_id',v_invitation.id::text,
      'evidence_withdrawn_at',v_now::text));
  return true;
end $$;

create or replace function sentinel_private.sentinel_managed_withdraw_rotation_invitation(
  p_org uuid,p_asset uuid,p_enrollment uuid,p_invitation uuid
) returns boolean language plpgsql security definer set search_path=''
as $$
declare
  v_actor uuid := auth.uid();
  v_actor_membership uuid;
  v_actor_member_role text;
  v_actor_role text;
  v_issuer_membership uuid;
  v_invitation public.sentinel_managed_rotation_invitations%rowtype;
  v_detail jsonb;
  v_now timestamptz;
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
    'target_enrollment_id',p_enrollment::text,
    'target_invitation_id',p_invitation::text));
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
    or v_actor is null or not public.is_sentinel_admin(p_org) then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'withdraw_rotation_invitation','refused',v_actor_role,v_detail);
    return false;
  end if;
  perform 1 from public.organizations where id=p_org for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'withdraw_rotation_invitation','refused',v_actor_role,v_detail);
    return false;
  end if;
  perform 1 from public.sentinel_assets where organization_id=p_org and id=p_asset for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'withdraw_rotation_invitation','refused',v_actor_role,v_detail);
    return false;
  end if;
  perform 1 from public.sentinel_managed_enrollments
    where organization_id=p_org and asset_id=p_asset and id=p_enrollment for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'withdraw_rotation_invitation','refused',v_actor_role,v_detail);
    return false;
  end if;
  select id into v_actor_membership from public.organization_members
    where organization_id=p_org and user_id=v_actor and role in ('owner','admin')
    for share;
  if v_actor_membership is null then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'withdraw_rotation_invitation','refused',v_actor_role,v_detail);
    return false;
  end if;
  select * into v_invitation from public.sentinel_managed_rotation_invitations
    where organization_id=p_org and asset_id=p_asset and enrollment_id=p_enrollment
      and id=p_invitation for update;
  if not found or v_invitation.consumed_at is not null then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'withdraw_rotation_invitation','refused',v_actor_role,v_detail);
    return false;
  end if;
  select id into v_issuer_membership from public.organization_members
    where organization_id=p_org and user_id=v_invitation.issued_by;
  v_detail := v_detail || pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
    'issuer_membership_id',v_issuer_membership::text,
    'invitation_created_at',v_invitation.created_at::text,
    'invitation_expires_at',v_invitation.expires_at::text));
  if v_invitation.withdrawn_at is not null then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,null,'withdraw_rotation_invitation','already_withdrawn',v_actor_role,
      v_detail || pg_catalog.jsonb_build_object(
        'evidence_invitation_id',v_invitation.id::text,
        'evidence_withdrawn_at',v_invitation.withdrawn_at::text));
    return true;
  end if;
  v_now := pg_catalog.clock_timestamp();
  update public.sentinel_managed_rotation_invitations
    set withdrawn_at=v_now, withdrawn_by=v_actor
    where organization_id=p_org and asset_id=p_asset and enrollment_id=p_enrollment
      and id=p_invitation and withdrawn_at is null;
  perform sentinel_private.sentinel_managed_action_audit(
    p_org,null,'withdraw_rotation_invitation','withdrawn',v_actor_role,
    v_detail || pg_catalog.jsonb_build_object(
      'evidence_invitation_id',v_invitation.id::text,
      'evidence_withdrawn_at',v_now::text));
  return true;
end $$;
