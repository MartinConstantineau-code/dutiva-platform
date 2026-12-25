-- ADR-0037 migration 0065: administrator-only managed-execution pause status.
-- The emergency pause is a database authority control only. This snapshot never
-- proves that a device stopped, rolled back, received a network message,
-- executed work, accessed data or reached a production system.

create function sentinel_private.sentinel_managed_execution_status(
  p_org uuid
) returns jsonb language plpgsql stable security definer set search_path=''
as $$
declare
  v_actor uuid := auth.uid();
  v_paused_at timestamptz;
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
    or v_actor is null or p_org is null
    or not public.is_sentinel_admin(p_org) then
    return null;
  end if;

  select managed_execution_paused_at into v_paused_at
    from public.organizations where id=p_org;
  if not found then return null; end if;

  return pg_catalog.jsonb_build_object(
    'organization_id',p_org::text,
    'managed_execution_paused',v_paused_at is not null,
    'managed_execution_paused_at_epoch_microseconds',case
      when v_paused_at is not null then
        pg_catalog.floor(extract(epoch from v_paused_at) * 1000000)::bigint
      end
  );
end;
$$;

revoke all on function sentinel_private.sentinel_managed_execution_status(uuid)
  from public,anon,authenticated,service_role,
    sentinel_command_verifier,sentinel_receipt_verifier,sentinel_enrollment_verifier,
    sentinel_dispatcher,sentinel_audit_exporter;
grant execute on function sentinel_private.sentinel_managed_execution_status(uuid)
  to authenticated;

create function public.sentinel_managed_execution_status(p_org uuid)
returns jsonb language plpgsql stable security invoker set search_path=''
as $$
begin
  return sentinel_private.sentinel_managed_execution_status(p_org);
end;
$$;

revoke all on function public.sentinel_managed_execution_status(uuid)
  from public,anon,authenticated,service_role,
    sentinel_command_verifier,sentinel_receipt_verifier,sentinel_enrollment_verifier,
    sentinel_dispatcher,sentinel_audit_exporter;
grant execute on function public.sentinel_managed_execution_status(uuid)
  to authenticated;

comment on function public.sentinel_managed_execution_status(uuid) is
  'ADR-0037 administrator-only emergency managed-execution pause snapshot; database authority evidence only, never device stop, rollback, network or execution proof.';
