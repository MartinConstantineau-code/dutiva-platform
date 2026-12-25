-- ADR-0037 migration 0067: exact receipt retry survives enrollment-key rotation.
-- Rotation installs a new current device key, but it must not erase acknowledgement
-- of receipt evidence already admitted under the immutable prior key. New receipt
-- authority still requires the current key.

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
  if not found then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'record_receipt','refused',v_actor_role,v_detail);
    return null;
  end if;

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
          'target_device_key_fingerprint',v_device_key_fingerprint,
          'evidence_receipt_id',v_existing.id::text,
          'evidence_recorded_at',v_existing.recorded_at::text));
      return v_existing.id;
    end if;
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'record_receipt','refused',v_actor_role,v_detail);
    return null;
  end if;

  -- A rotated-out key retains no authority to add new evidence. Exact retry is
  -- reconciled above from the immutable receipt row before this current-key
  -- check, so rotation cannot erase acknowledgment of evidence already admitted.
  if p_device_key_fingerprint <> v_device_key_fingerprint then
    perform sentinel_private.sentinel_managed_action_audit(
      p_org,p_command,'record_receipt','refused',v_actor_role,v_detail);
    return null;
  end if;
  v_detail := v_detail || pg_catalog.jsonb_build_object(
    'target_device_key_fingerprint',v_device_key_fingerprint);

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
        'target_device_key_fingerprint',v_device_key_fingerprint,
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
  'ADR-0037 audited inert receipt boundary for the dedicated verifier; exact immutable evidence reconciles after rotation, while new rows require the current key.';

-- Returns the public key for one exact immutable receipt when its signing key
-- has since rotated. This is a narrow verifier lookup for exact-retry
-- reconciliation only: it invents no keys, scans no tables and gives a retired
-- key no authority to add a new receipt.
create function sentinel_private.sentinel_managed_receipt_exact_key(
  p_org uuid,
  p_command uuid,
  p_receipt uuid,
  p_nonce text,
  p_receipt_digest text,
  p_outcome text,
  p_signature_hex text,
  p_receipted_at timestamptz
) returns table(public_key_hex text, key_fingerprint text)
language sql
security definer
stable
set search_path = ''
as $$
  select coalesce(rotation.old_public_key_hex,enrollment.public_key_hex),
    receipt.device_key_fingerprint
    from public.sentinel_managed_command_receipts receipt
    join public.sentinel_managed_enrollments enrollment
      on enrollment.organization_id=receipt.organization_id
     and enrollment.asset_id=receipt.asset_id
     and enrollment.id=receipt.enrollment_id
    left join public.sentinel_managed_enrollment_key_rotations rotation
      on rotation.organization_id=receipt.organization_id
     and rotation.asset_id=receipt.asset_id
     and rotation.enrollment_id=receipt.enrollment_id
     and rotation.old_key_fingerprint=receipt.device_key_fingerprint
   where receipt.organization_id=p_org
     and receipt.command_id=p_command
     and receipt.id=p_receipt
     and receipt.nonce=p_nonce
     and receipt.receipt_digest=p_receipt_digest
     and receipt.outcome=p_outcome
     and receipt.signature_hex=p_signature_hex
     and receipt.receipted_at=p_receipted_at
   order by rotation.rotated_at desc nulls last
   limit 1;
$$;

create function public.sentinel_managed_receipt_exact_key(
  p_org uuid,
  p_command uuid,
  p_receipt uuid,
  p_nonce text,
  p_receipt_digest text,
  p_outcome text,
  p_signature_hex text,
  p_receipted_at timestamptz
) returns table(public_key_hex text, key_fingerprint text)
language sql
security invoker
stable
set search_path = ''
as $$
  select * from sentinel_private.sentinel_managed_receipt_exact_key(
    p_org,p_command,p_receipt,p_nonce,p_receipt_digest,p_outcome,
    p_signature_hex,p_receipted_at);
$$;

revoke all on function
  sentinel_private.sentinel_managed_receipt_exact_key(uuid,uuid,uuid,text,text,text,text,timestamptz),
  public.sentinel_managed_receipt_exact_key(uuid,uuid,uuid,text,text,text,text,timestamptz)
  from public, anon, authenticated, service_role,
    sentinel_command_verifier, sentinel_enrollment_verifier, sentinel_dispatcher,
    sentinel_audit_exporter;

grant execute on function
  sentinel_private.sentinel_managed_receipt_exact_key(uuid,uuid,uuid,text,text,text,text,timestamptz),
  public.sentinel_managed_receipt_exact_key(uuid,uuid,uuid,text,text,text,text,timestamptz)
  to sentinel_receipt_verifier;

comment on function public.sentinel_managed_receipt_exact_key(uuid,uuid,uuid,text,text,text,text,timestamptz) is
  'ADR-0037 narrow exact-receipt key lookup for verifier retry after rotation; no new receipt authority or table scan.';
