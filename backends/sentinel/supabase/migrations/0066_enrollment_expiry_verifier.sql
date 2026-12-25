-- ADR-0037 migration 0066: proof-bound enrollment expiry lookup for the
-- dedicated enrollment verifier. The timestamp is renewal scheduling input
-- only; it is not dispatch, execution, access, device-health or connectivity
-- authority.

create function sentinel_private.sentinel_managed_enrollment_expiry(
  p_org uuid,p_asset uuid,p_enrollment uuid
) returns timestamptz language plpgsql stable security definer set search_path=''
as $$
declare
  v_expires_at timestamptz;
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
    or p_org is null or p_asset is null or p_enrollment is null then
    return null;
  end if;
  select expires_at into v_expires_at
    from public.sentinel_managed_enrollments
    where organization_id=p_org and asset_id=p_asset and id=p_enrollment;
  if not found then return null; end if;
  return v_expires_at;
end;
$$;

revoke all on function sentinel_private.sentinel_managed_enrollment_expiry(uuid,uuid,uuid)
  from public,anon,authenticated,service_role,
    sentinel_command_verifier,sentinel_receipt_verifier,
    sentinel_dispatcher,sentinel_audit_exporter;
grant execute on function sentinel_private.sentinel_managed_enrollment_expiry(uuid,uuid,uuid)
  to sentinel_enrollment_verifier;

create function public.sentinel_managed_enrollment_expiry(
  p_org uuid,p_asset uuid,p_enrollment uuid
) returns timestamptz language plpgsql stable security invoker set search_path=''
as $$
begin
  return sentinel_private.sentinel_managed_enrollment_expiry(p_org,p_asset,p_enrollment);
end;
$$;

revoke all on function public.sentinel_managed_enrollment_expiry(uuid,uuid,uuid)
  from public,anon,authenticated,service_role,
    sentinel_command_verifier,sentinel_receipt_verifier,
    sentinel_dispatcher,sentinel_audit_exporter;
grant execute on function public.sentinel_managed_enrollment_expiry(uuid,uuid,uuid)
  to sentinel_enrollment_verifier;

comment on function public.sentinel_managed_enrollment_expiry(uuid,uuid,uuid) is
  'ADR-0037 enrollment expiry lookup for the dedicated enrollment verifier; renewal scheduling input only, never execution or connectivity authority.';
