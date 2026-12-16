-- ADR-0037 migration 0046: emergency managed-execution pause audit. These
-- rows record accepted, idempotent and refused pause administration as
-- evidence only; they do not prove that any device stopped, rolled back,
-- received a network message, executed work, accessed data or reached a
-- production system. Actor references are membership-row identifiers, never
-- auth user identifiers.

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
    or (action='create_plan' and outcome in ('created','already_created','refused'))
    or (action='reserve_review' and outcome in ('reserved_for_review','already_reserved','refused'))
    or (action='set_execution_paused' and outcome in ('paused','already_paused','resumed','already_resumed','refused'))
  );

create or replace function sentinel_private.sentinel_managed_set_execution_paused(
  p_org uuid, p_paused boolean
) returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := auth.uid();
  v_actor_membership uuid;
  v_actor_member_role text;
  v_actor_role text;
  v_before timestamptz;
  v_after timestamptz;
  v_outcome text;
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
    'requested_paused',p_paused
  ));

  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
     or v_actor is null or p_org is null or p_paused is null then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'set_execution_paused','refused',v_actor_role,v_detail);
    return false;
  end if;
  if not exists (select 1 from public.organization_members
    where organization_id=p_org and user_id=v_actor and role in ('owner','admin')) then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'set_execution_paused','refused',v_actor_role,v_detail);
    return false;
  end if;
  select managed_execution_paused_at into v_before from public.organizations
    where id=p_org and deletion_requested_at is null for update;
  if not found then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'set_execution_paused','refused',v_actor_role,v_detail);
    return false;
  end if;
  perform 1 from public.organization_members where organization_id=p_org
    and user_id=v_actor and role in ('owner','admin') for share;
  if not found then
    perform sentinel_private.sentinel_managed_plan_audit(
      p_org,'set_execution_paused','refused',v_actor_role,v_detail);
    return false;
  end if;
  perform pg_catalog.set_config('sentinel.managed_pause_write','on',true);
  update public.organizations
     set managed_execution_paused_at = case
       when p_paused then coalesce(managed_execution_paused_at, pg_catalog.clock_timestamp())
       else null end
   where id=p_org
   returning managed_execution_paused_at into v_after;
  v_outcome := case
    when p_paused and v_before is null then 'paused'
    when p_paused then 'already_paused'
    when v_before is not null then 'resumed'
    else 'already_resumed' end;
  perform sentinel_private.sentinel_managed_plan_audit(
    p_org,'set_execution_paused',v_outcome,v_actor_role,
    v_detail || pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
      'evidence_paused_at',v_after::text,
      'previous_paused_at',v_before::text)));
  return true;
end;
$$;

comment on function public.sentinel_managed_set_execution_paused(uuid,boolean) is
  'ADR-0037 authenticated emergency managed-execution pause control; audited evidence only, never proof of device stop, rollback or execution.';
