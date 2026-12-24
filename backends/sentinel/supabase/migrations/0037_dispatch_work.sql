-- ADR-0037 migration 0037: narrow dispatcher lookup for one currently claimed
-- command. The result is the exact signed work package the dispatcher may carry;
-- it is not network dispatch, device execution, data access or production
-- connectivity. Asset network identifiers are deliberately not exposed here:
-- execution-channel routing remains a separate production design decision.

create function sentinel_private.sentinel_managed_dispatch_work(
  p_org uuid,p_command uuid
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare
  v_state text;
  v_command public.sentinel_managed_commands%rowtype;
  v_plan public.sentinel_managed_plans%rowtype;
  v_enrollment public.sentinel_managed_enrollments%rowtype;
  v_signer_key public.sentinel_managed_signer_keys%rowtype;
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
    or p_org is null or p_command is null then
    return null;
  end if;

  -- Migration 0036's shared helper locks and revalidates the authority chain.
  -- 'current' also means this command already has its one dispatch claim.
  v_state := sentinel_private.sentinel_managed_dispatch_authority_state(
    p_org,p_command,false);
  if v_state<>'current' then
    return null;
  end if;

  select * into v_command from public.sentinel_managed_commands
    where organization_id=p_org and id=p_command;
  select * into v_plan from public.sentinel_managed_plans
    where organization_id=p_org and id=v_command.plan_id;
  select * into v_enrollment from public.sentinel_managed_enrollments
    where organization_id=p_org and asset_id=v_command.asset_id
      and id=v_command.enrollment_id;
  select * into v_signer_key from public.sentinel_managed_signer_keys
    where organization_id=p_org and key_id=v_command.signer_key_id;
  if not found or v_command.nonce<>v_command.command_digest
     or v_command.issued_at<>pg_catalog.date_trunc('second',v_command.issued_at)
     or v_command.expires_at<>pg_catalog.date_trunc('second',v_command.expires_at)
     or v_plan.parameters_digest<>pg_catalog.encode(extensions.digest(v_plan.parameters,'sha256'),'hex')
     or v_signer_key.key_fingerprint<>v_command.signer_key_fingerprint then
    return null;
  end if;

  -- UUIDs and integer timestamps are text because this object reconstructs the
  -- exact canonical command envelope fields. The dispatcher must still verify
  -- the signature and digest before handing the package to an execution channel.
  return pg_catalog.jsonb_build_object(
    'envelope',pg_catalog.jsonb_build_object(
      'key_id',v_command.signer_key_id,
      'command_id',v_command.id::text,
      'tenant_id',v_command.organization_id::text,
      'asset_id',v_command.asset_id::text,
      'enrollment_id',v_command.enrollment_id::text,
      'actor_id',v_plan.actor_id::text,
      'grant_id',v_plan.grant_id::text,
      'approval_id',v_command.approval_id::text,
      'capability',v_plan.capability,
      'policy_version',v_plan.policy_version::text,
      'parameters_sha256',v_plan.parameters_digest,
      'issued_at',pg_catalog.floor(extract(epoch from v_command.issued_at))::bigint::text,
      'expires_at',pg_catalog.floor(extract(epoch from v_command.expires_at))::bigint::text
    ),
    'signature_hex',v_command.signature_hex,
    'parameters_hex',pg_catalog.encode(v_plan.parameters,'hex'),
    'device_public_key_hex',v_enrollment.public_key_hex,
    'device_key_fingerprint',v_enrollment.key_fingerprint,
    'signer_public_key_hex',v_signer_key.public_key_hex,
    'signer_key_fingerprint',v_signer_key.key_fingerprint
  );
end $$;

create function public.sentinel_managed_dispatch_work(
  p_org uuid,p_command uuid
) returns jsonb language plpgsql security invoker set search_path=''
as $$
begin
  return sentinel_private.sentinel_managed_dispatch_work(p_org,p_command);
end;
$$;

revoke all on function
  sentinel_private.sentinel_managed_dispatch_work(uuid,uuid),
  public.sentinel_managed_dispatch_work(uuid,uuid)
  from public, anon, authenticated, service_role,
    sentinel_command_verifier, sentinel_receipt_verifier, sentinel_enrollment_verifier,
    sentinel_dispatcher;
grant execute on function
  sentinel_private.sentinel_managed_dispatch_work(uuid,uuid),
  public.sentinel_managed_dispatch_work(uuid,uuid)
  to sentinel_dispatcher;

comment on function public.sentinel_managed_dispatch_work(uuid,uuid) is
  'ADR-0037 narrow exact work-package lookup for one currently claimed command; not dispatch or execution proof.';
