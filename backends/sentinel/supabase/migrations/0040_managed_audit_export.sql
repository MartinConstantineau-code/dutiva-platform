-- ADR-0037 migration 0040: bounded tenant/service export of managed audit
-- evidence. The export is read-only evidence for independent verification; it
-- does not authorize dispatch, prove network delivery, device execution,
-- device stop/rollback, data access or production connectivity. The dedicated
-- exporter is only a least-privilege database principal: production archival
-- credentials, scheduling, transport and retention policy remain open.

-- The exporter is a separate no-login principal. It has no table or sequence
-- privilege and can reach only its bounded export RPC below. Tenant members do
-- not share that machine boundary: authenticated callers must be an owner or
-- admin of the exact organization they export.
do $$
begin
  create role sentinel_audit_exporter nologin;
exception when duplicate_object then null;
end $$;
do $$
begin
  if exists (select 1 from pg_catalog.pg_roles where rolname='authenticator') then
    execute 'grant sentinel_audit_exporter to authenticator';
  end if;
end $$;

grant usage on schema sentinel_private to sentinel_audit_exporter;

revoke all on public.sentinel_managed_audit_events from sentinel_audit_exporter;
revoke all on sequence public.sentinel_managed_audit_events_sequence_seq from sentinel_audit_exporter;
revoke all on function sentinel_private.sentinel_managed_audit_append(uuid,uuid,text,text,text,jsonb)
  from sentinel_audit_exporter;

-- Shared row shaping is not directly executable by any exposed principal. It
-- intentionally performs no authorization decision; the two narrow wrappers
-- below are the only tenant and service admission boundaries.
create function sentinel_private.sentinel_managed_audit_export_rows(
  p_org uuid,p_after_sequence bigint,p_limit integer
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare
  v_after bigint := coalesce(p_after_sequence,0);
  v_limit integer := coalesce(p_limit,100);
  v_rows jsonb;
  v_next bigint;
  v_has_more boolean;
begin
  if p_org is null or v_after<0 or v_limit<1 or v_limit>100 then
    return null;
  end if;

  with page as (
    select *
      from public.sentinel_managed_audit_events
     where organization_id=p_org and sequence>v_after
     order by sequence
     limit v_limit
  )
  select coalesce(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
           'sequence',page.sequence,
           'id',page.id::text,
           'organization_id',page.organization_id::text,
           'command_id',page.command_id::text,
           'action',page.action,
           'outcome',page.outcome,
           'actor_role',page.actor_role,
           'detail',page.detail,
           'created_at_epoch_microseconds',
             pg_catalog.floor(extract(epoch from page.created_at) * 1000000)::bigint,
           'previous_hash',page.previous_hash,
           'row_hash',page.row_hash
         ) order by page.sequence),'[]'::jsonb),
         pg_catalog.max(page.sequence)
    into v_rows,v_next
    from page;

  v_next := coalesce(v_next,v_after);
  select exists(
    select 1 from public.sentinel_managed_audit_events
     where organization_id=p_org and sequence>v_next
  ) into v_has_more;

  return pg_catalog.jsonb_build_object(
    'export_version',1,
    'hash_domain','DUTIVA-SENTINEL-MANAGED-AUDIT-V1',
    'organization_id',p_org::text,
    'after_sequence',v_after,
    'limit',v_limit,
    'next_after_sequence',v_next,
    'has_more',v_has_more,
    'rows',v_rows
  );
end;
$$;

create function sentinel_private.sentinel_managed_audit_export_tenant(
  p_org uuid,p_after_sequence bigint,p_limit integer
) returns jsonb language plpgsql security definer set search_path=''
as $$
begin
  if p_org is null or not sentinel_private.is_sentinel_admin(p_org) then
    return null;
  end if;
  return sentinel_private.sentinel_managed_audit_export_rows(
    p_org,p_after_sequence,p_limit);
end;
$$;

create function public.sentinel_managed_audit_export(
  p_org uuid,p_after_sequence bigint,p_limit integer
) returns jsonb language plpgsql security invoker set search_path=''
as $$
begin
  return sentinel_private.sentinel_managed_audit_export_tenant(
    p_org,p_after_sequence,p_limit);
end;
$$;

create function sentinel_private.sentinel_managed_audit_export_service(
  p_org uuid,p_after_sequence bigint,p_limit integer
) returns jsonb language plpgsql security definer set search_path=''
as $$
begin
  return sentinel_private.sentinel_managed_audit_export_rows(
    p_org,p_after_sequence,p_limit);
end;
$$;

create function public.sentinel_managed_audit_service_export(
  p_org uuid,p_after_sequence bigint,p_limit integer
) returns jsonb language plpgsql security invoker set search_path=''
as $$
begin
  return sentinel_private.sentinel_managed_audit_export_service(
    p_org,p_after_sequence,p_limit);
end;
$$;

revoke all on function
  sentinel_private.sentinel_managed_audit_export_rows(uuid,bigint,integer),
  sentinel_private.sentinel_managed_audit_export_tenant(uuid,bigint,integer),
  public.sentinel_managed_audit_export(uuid,bigint,integer),
  sentinel_private.sentinel_managed_audit_export_service(uuid,bigint,integer),
  public.sentinel_managed_audit_service_export(uuid,bigint,integer)
  from public, anon, authenticated, service_role,
    sentinel_command_verifier, sentinel_receipt_verifier, sentinel_enrollment_verifier,
    sentinel_dispatcher, sentinel_audit_exporter;

grant execute on function
  sentinel_private.sentinel_managed_audit_export_tenant(uuid,bigint,integer),
  public.sentinel_managed_audit_export(uuid,bigint,integer)
  to authenticated;
grant execute on function
  sentinel_private.sentinel_managed_audit_export_service(uuid,bigint,integer),
  public.sentinel_managed_audit_service_export(uuid,bigint,integer)
  to sentinel_audit_exporter;

comment on function public.sentinel_managed_audit_export(uuid,bigint,integer) is
  'ADR-0037 bounded read-only audit export for tenant owners/admins; evidence only, not execution proof.';
comment on function public.sentinel_managed_audit_service_export(uuid,bigint,integer) is
  'ADR-0037 bounded read-only audit export for the dedicated audit-exporter principal; evidence only, not execution proof.';
