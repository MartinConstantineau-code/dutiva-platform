-- ADR-0037 migration 0047: managed-command cancellation audit. These rows
-- record accepted, idempotent and refused cancellation administration as
-- evidence only. Cancellation evidence does not prove that any device stopped,
-- rolled back, received a network message, executed work, accessed data or
-- reached a production system. Actor references are membership-row identifiers,
-- never auth user identifiers.

alter table public.sentinel_managed_audit_events
  drop constraint if exists sentinel_managed_audit_events_action_outcome;
create function sentinel_private.sentinel_managed_action_audit(
  p_org uuid,
  p_command uuid,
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
    p_org,p_command,p_action,p_outcome,p_actor_role,coalesce(p_detail,'{}'::jsonb));
end;
$$;

create or replace function sentinel_private.sentinel_managed_plan_audit(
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
  perform sentinel_private.sentinel_managed_action_audit(
    p_org,null,p_action,p_outcome,p_actor_role,p_detail);
end;
$$;

revoke all on function sentinel_private.sentinel_managed_action_audit(uuid,uuid,text,text,text,jsonb)
  from public, anon, authenticated, service_role, sentinel_audit_exporter,
    sentinel_dispatcher, sentinel_command_verifier, sentinel_receipt_verifier,
    sentinel_enrollment_verifier;

alter table public.sentinel_managed_audit_events
  add constraint sentinel_managed_audit_events_action_outcome check (
    (action='begin_dispatch' and outcome in ('claimed','already_claimed','refused'))
    or (action='recheck_execution' and outcome in ('ready','refused'))
    or (action='dispatch_work' and outcome in ('returned','refused'))
    or (action='issue_grant' and outcome in ('issued','refused'))
    or (action='revoke_grant' and outcome in ('revoked','already_revoked','refused'))
    or (action='approve_plan' and outcome in ('approved','already_approved','refused'))
    or (action='withdraw_approval' and outcome in ('withdrawn','already_withdrawn','refused'))
    or (action='create_plan' and outcome in ('created','already_created','refused'))
    or (action='reserve_review' and outcome in ('reserved_for_review','already_reserved','refused'))
    or (action='set_execution_paused' and outcome in ('paused','already_paused','resumed','already_resumed','refused'))
    or (action='cancel_command' and outcome in ('cancelled','already_cancelled','refused'))
  );

create or replace function sentinel_private.sentinel_managed_cancel_command(
  p_org uuid,p_command uuid
) returns boolean language plpgsql security definer set search_path=''
as $$
declare
  v_actor uuid := auth.uid();
  v_actor_membership uuid;
  v_actor_member_role text;
  v_actor_role text;
  v_command public.sentinel_managed_commands%rowtype;
  v_cancelled_at timestamptz;
  v_detail jsonb;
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
    'target_command_id',p_command::text
  ));

  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
    or v_actor is null or p_org is null or p_command is null
    or not public.is_sentinel_admin(p_org) then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'cancel_command','refused',v_actor_role,v_detail);
    return false;
  end if;
  select * into v_command from public.sentinel_managed_commands
    where organization_id=p_org and id=p_command;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'cancel_command','refused',v_actor_role,v_detail);
    return false;
  end if;
  v_detail := v_detail || pg_catalog.jsonb_build_object(
    'target_asset_id',v_command.asset_id::text,
    'target_enrollment_id',v_command.enrollment_id::text,
    'target_plan_id',v_command.plan_id::text,
    'evidence_approval_id',v_command.approval_id::text);
  perform 1 from public.organizations where id=p_org for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'cancel_command','refused',v_actor_role,v_detail);
    return false;
  end if;
  perform 1 from public.sentinel_assets
    where organization_id=p_org and id=v_command.asset_id for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'cancel_command','refused',v_actor_role,v_detail);
    return false;
  end if;
  perform 1 from public.sentinel_managed_enrollments
    where organization_id=p_org and asset_id=v_command.asset_id
      and id=v_command.enrollment_id for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'cancel_command','refused',v_actor_role,v_detail);
    return false;
  end if;
  perform 1 from public.sentinel_managed_commands
    where organization_id=p_org and id=p_command for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'cancel_command','refused',v_actor_role,v_detail);
    return false;
  end if;
  perform 1 from public.organization_members where organization_id=p_org
    and user_id=v_actor and role in ('owner','admin') for share;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'cancel_command','refused',v_actor_role,v_detail);
    return false;
  end if;

  select cancelled_at into v_cancelled_at from public.sentinel_managed_command_cancellations
    where organization_id=p_org and command_id=p_command;
  if found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'cancel_command','already_cancelled',v_actor_role,
      v_detail || pg_catalog.jsonb_build_object('evidence_cancelled_at',v_cancelled_at::text));
    return true;
  end if;
  if exists (select 1 from public.sentinel_managed_command_receipts
    where organization_id=p_org and command_id=p_command
      and outcome in ('refused','succeeded','failed')) then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'cancel_command','refused',v_actor_role,v_detail);
    return false;
  end if;

  insert into public.sentinel_managed_command_cancellations
    (organization_id,command_id,cancelled_by,cancelled_at)
    values (p_org,p_command,v_actor,pg_catalog.clock_timestamp())
    returning cancelled_at into v_cancelled_at;
  perform sentinel_private.sentinel_managed_action_audit(
    p_org,p_command,'cancel_command','cancelled',v_actor_role,
    v_detail || pg_catalog.jsonb_build_object('evidence_cancelled_at',v_cancelled_at::text));
  return true;
end $$;

comment on function public.sentinel_managed_cancel_command(uuid,uuid) is
  'ADR-0037 administrator cancellation evidence for an admitted command; audited retries preserve first cancellation evidence and do not prove device stop or rollback.';
