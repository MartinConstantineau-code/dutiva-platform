-- ADR-0037 migration 0058: export completeness anchors. An anchor is an
-- append-only audit-chain row written by the dedicated exporter principal. Its
-- previous-hash link commits the chain head at that instant, so a verified
-- export ending at an anchor proves continuity through that anchor instead of
-- relying only on the server's transient has_more assertion. It does not prove
-- network delivery, dispatch, execution, rollback, immutable transport or
-- retention; production credentials and scheduling remain open.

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
  );

-- The anchor writer is deliberately idempotent while the current chain head is
-- already an anchor: an exact retry after a lost response does not duplicate
-- evidence. Once any newer audit row exists, a new anchor is required and
-- appended. The per-organization advisory lock is the same lock used by the
-- chain writer, so the head check and append are serialized with every other
-- audit append for that organization.
create function sentinel_private.sentinel_managed_audit_anchor_export(
  p_org uuid
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare
  v_latest public.sentinel_managed_audit_events%rowtype;
  v_anchor_detail constant jsonb := pg_catalog.jsonb_build_object(
    'target_organization_id',p_org::text,
    'anchor_version',1);
  v_appended boolean := false;
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
     or p_org is null then
    return null;
  end if;

  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_org::text,37));
  select * into v_latest
    from public.sentinel_managed_audit_events
   where organization_id=p_org
   order by sequence desc
   limit 1;

  if not found
     or v_latest.command_id is not null
     or v_latest.action<>'anchor_export'
     or v_latest.outcome<>'anchored'
     or v_latest.actor_role<>'sentinel_audit_exporter'
     or v_latest.detail<>v_anchor_detail then
    perform sentinel_private.sentinel_managed_audit_append(
      p_org,null,'anchor_export','anchored','sentinel_audit_exporter',
      v_anchor_detail);
    select * into v_latest
      from public.sentinel_managed_audit_events
     where organization_id=p_org
     order by sequence desc
     limit 1;
    v_appended := true;
  end if;

  return pg_catalog.jsonb_build_object(
    'anchor_version',1,
    'organization_id',p_org::text,
    'sequence',v_latest.sequence,
    'id',v_latest.id::text,
    'row_hash',v_latest.row_hash,
    'appended',v_appended);
end;
$$;

create function public.sentinel_managed_audit_anchor_export(
  p_org uuid
) returns jsonb language plpgsql security invoker set search_path=''
as $$
begin
  return sentinel_private.sentinel_managed_audit_anchor_export(p_org);
end;
$$;

revoke all on function
  sentinel_private.sentinel_managed_audit_anchor_export(uuid),
  public.sentinel_managed_audit_anchor_export(uuid)
  from public, anon, authenticated, service_role,
    sentinel_command_verifier, sentinel_receipt_verifier, sentinel_enrollment_verifier,
    sentinel_dispatcher, sentinel_audit_exporter;
grant execute on function
  sentinel_private.sentinel_managed_audit_anchor_export(uuid),
  public.sentinel_managed_audit_anchor_export(uuid)
  to sentinel_audit_exporter;

comment on function public.sentinel_managed_audit_anchor_export(uuid) is
  'ADR-0037 retry-safe audit-export completeness anchor for the dedicated exporter principal; evidence only, not execution proof.';
