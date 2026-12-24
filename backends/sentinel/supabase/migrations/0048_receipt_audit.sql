-- ADR-0037 migration 0048: managed device-receipt recording audit. These rows
-- record accepted, exact-retry and refused database receipt operations as
-- evidence only. A receipt remains device-claimed outcome evidence, never
-- independent verification, and these audit rows do not prove network delivery,
-- device execution, device stop/rollback, data access or production
-- connectivity. The actor is the narrow verifier database boundary; PostgreSQL
-- still cannot validate Ed25519 itself.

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
    or (action='cancel_command' and outcome in ('cancelled','already_cancelled','refused'))
    or (action='record_receipt' and outcome in ('recorded','already_recorded','refused'))
  );

create or replace function sentinel_private.sentinel_managed_record_receipt(
  p_org uuid,
  p_command uuid,
  p_receipt uuid,
  p_nonce text,
  p_receipt_digest text,
  p_outcome text,
  p_signature_hex text,
  p_device_key_fingerprint text,
  p_receipted_at timestamptz
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_command public.sentinel_managed_commands%rowtype;
  v_existing public.sentinel_managed_command_receipts%rowtype;
  v_now timestamptz;
  v_device_key_fingerprint text;
  v_recorded_at timestamptz;
  v_detail jsonb;
  v_actor_role text := 'sentinel_receipt_verifier';
begin
  v_detail := pg_catalog.jsonb_strip_nulls(pg_catalog.jsonb_build_object(
    'target_organization_id',p_org::text,
    'target_command_id',p_command::text,
    'target_receipt_id',p_receipt::text,
    'receipt_nonce',p_nonce,
    'receipt_digest',p_receipt_digest,
    'receipt_outcome',p_outcome,
    'provided_device_key_fingerprint',p_device_key_fingerprint,
    'receipted_at',p_receipted_at::text
  ));

  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
     or p_org is null or p_command is null or p_receipt is null
     or p_nonce is null or p_nonce !~ '^[0-9a-f]{64}$'
     or p_receipt_digest is null or p_receipt_digest !~ '^[0-9a-f]{64}$'
     or p_outcome is null or p_outcome not in ('refused','succeeded','failed','partial','unknown')
     or p_signature_hex is null or p_signature_hex !~ '^[0-9a-f]{128}$'
     or p_device_key_fingerprint is null or p_device_key_fingerprint !~ '^[0-9a-f]{64}$'
     or p_receipted_at is null then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'record_receipt','refused',v_actor_role,v_detail);
    return null;
  end if;

  perform 1 from public.organizations where id=p_org for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'record_receipt','refused',v_actor_role,v_detail);
    return null;
  end if;
  -- Read the immutable chain first, then lock in the same parent-to-child
  -- order as enrollment revocation and command admission. The command row is
  -- locked below only for new receipt/state admission.
  select * into v_command from public.sentinel_managed_commands
    where organization_id=p_org and id=p_command;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'record_receipt','refused',v_actor_role,v_detail);
    return null;
  end if;
  v_detail := v_detail || pg_catalog.jsonb_build_object(
    'target_asset_id',v_command.asset_id::text,
    'target_enrollment_id',v_command.enrollment_id::text,
    'target_plan_id',v_command.plan_id::text,
    'evidence_approval_id',v_command.approval_id::text);

  select e.key_fingerprint into v_device_key_fingerprint
    from public.sentinel_managed_enrollments e
   where e.organization_id=p_org and e.asset_id=v_command.asset_id
     and e.id=v_command.enrollment_id;
  if not found or p_device_key_fingerprint <> v_device_key_fingerprint then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'record_receipt','refused',v_actor_role,v_detail);
    return null;
  end if;
  v_detail := v_detail || pg_catalog.jsonb_build_object(
    'target_device_key_fingerprint',v_device_key_fingerprint);

  v_now := pg_catalog.clock_timestamp();
  if p_receipted_at > v_now + interval '5 minutes'
     or p_receipted_at < v_command.issued_at - interval '5 minutes' then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'record_receipt','refused',v_actor_role,v_detail);
    return null;
  end if;

  select * into v_existing from public.sentinel_managed_command_receipts
    where organization_id=p_org and command_id=p_command and id=p_receipt;
  if found then
    if v_existing.nonce=p_nonce
       and v_existing.receipt_digest=p_receipt_digest
       and v_existing.outcome=p_outcome
       and v_existing.signature_hex=p_signature_hex
       and v_existing.asset_id=v_command.asset_id
       and v_existing.enrollment_id=v_command.enrollment_id
       and v_existing.device_key_fingerprint=p_device_key_fingerprint
       and v_existing.receipted_at=p_receipted_at then
      perform sentinel_private.sentinel_managed_action_audit(
        p_org,p_command,'record_receipt','already_recorded',v_actor_role,
        v_detail || pg_catalog.jsonb_build_object(
          'evidence_receipt_id',v_existing.id::text,
          'evidence_recorded_at',v_existing.recorded_at::text));
      return v_existing.id;
    end if;
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'record_receipt','refused',v_actor_role,v_detail);
    return null;
  end if;

  -- A new receipt is current device evidence. Revocation and expiry must not
  -- erase prior rows, but they do end the key's authority to add new rows.
  perform 1 from public.organizations
    where id=p_org and deletion_requested_at is null for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'record_receipt','refused',v_actor_role,v_detail);
    return null;
  end if;
  perform 1 from public.sentinel_assets
    where organization_id=p_org and id=v_command.asset_id
      and archived_at is null and kind in ('host','device') for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'record_receipt','refused',v_actor_role,v_detail);
    return null;
  end if;
  perform 1 from public.sentinel_managed_enrollments e
    where e.organization_id=p_org and e.asset_id=v_command.asset_id
      and e.id=v_command.enrollment_id and e.expires_at>v_now
      and not exists (select 1 from public.sentinel_managed_enrollment_revocations r
        where r.organization_id=p_org and r.enrollment_id=e.id)
    for update of e;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'record_receipt','refused',v_actor_role,v_detail);
    return null;
  end if;
  perform 1 from public.sentinel_managed_commands
    where organization_id=p_org and id=p_command for update;
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'record_receipt','refused',v_actor_role,v_detail);
    return null;
  end if;

  -- Partial and unknown are recoverable progress evidence. A refused,
  -- succeeded or failed command is terminal for this command identity; a
  -- later attempt requires a new approved plan and command.
  if exists (select 1 from public.sentinel_managed_command_receipts
    where organization_id=p_org and command_id=p_command
      and outcome in ('refused','succeeded','failed')) then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'record_receipt','refused',v_actor_role,v_detail);
    return null;
  end if;

  begin
    insert into public.sentinel_managed_command_receipts
      (organization_id,command_id,asset_id,enrollment_id,id,nonce,receipt_digest,
       outcome,signature_hex,device_key_fingerprint,receipted_at,recorded_at)
      values (p_org,p_command,v_command.asset_id,v_command.enrollment_id,p_receipt,
        p_nonce,p_receipt_digest,p_outcome,p_signature_hex,
        p_device_key_fingerprint,p_receipted_at,v_now)
      returning recorded_at into v_recorded_at;
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'record_receipt','recorded',v_actor_role,
      v_detail || pg_catalog.jsonb_build_object(
        'evidence_receipt_id',p_receipt::text,
        'evidence_recorded_at',v_recorded_at::text));
    return p_receipt;
  exception when unique_violation then
    -- Reconcile below; a reused nonce or receipt id with different facts fails.
  end;

  select * into v_existing from public.sentinel_managed_command_receipts
    where organization_id=p_org and command_id=p_command and id=p_receipt;
  if found
     and v_existing.nonce=p_nonce
     and v_existing.receipt_digest=p_receipt_digest
     and v_existing.outcome=p_outcome
     and v_existing.signature_hex=p_signature_hex
     and v_existing.asset_id=v_command.asset_id
     and v_existing.enrollment_id=v_command.enrollment_id
     and v_existing.device_key_fingerprint=p_device_key_fingerprint
     and v_existing.receipted_at=p_receipted_at then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'record_receipt','already_recorded',v_actor_role,
      v_detail || pg_catalog.jsonb_build_object(
        'evidence_receipt_id',v_existing.id::text,
        'evidence_recorded_at',v_existing.recorded_at::text));
    return v_existing.id;
  end if;
  perform sentinel_private.sentinel_managed_action_audit(
    p_org,p_command,'record_receipt','refused',v_actor_role,v_detail);
  return null;
end;
$$;

comment on function public.sentinel_managed_record_receipt(uuid,uuid,uuid,text,text,text,text,text,timestamptz) is
  'ADR-0037 audited inert receipt boundary for the dedicated verifier; receipt rows are device-claimed evidence, never independent verification.';
