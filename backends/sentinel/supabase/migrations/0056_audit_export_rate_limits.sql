-- ADR-0037 migration 0056: distributed fixed-minute audit-export ceiling.
-- Internal audit export is a privileged evidence-preservation path. Its
-- ceiling shares the verifier counter table but uses an isolated bucket so
-- proof verification, dispatcher preflight and archival export traffic cannot
-- consume one another's allowance. This remains a defensive ceiling, not a
-- production rollout budget, archival schedule, retention policy or WAF rule.

alter table public.sentinel_managed_verifier_rate_windows
  drop constraint if exists sentinel_managed_verifier_rate_windows_bucket_check;
alter table public.sentinel_managed_verifier_rate_windows
  add constraint sentinel_managed_verifier_rate_windows_bucket_check
  check (bucket in ('enrollment','command','receipt','dispatcher','audit_export'));

-- Replace the bucket-validating implementation before pinning the audit-export
-- wrapper. Unknown buckets still fail closed.
create or replace function sentinel_private.sentinel_verifier_rate_limit_at(
  p_bucket text, p_limit integer, p_now timestamptz
) returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_window timestamptz;
  v_count bigint;
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
     or p_bucket is null
     or p_bucket not in ('enrollment','command','receipt','dispatcher','audit_export')
     or p_limit is null or p_limit < 1 or p_now is null then
    return false;
  end if;
  v_window := pg_catalog.date_trunc('minute', p_now);
  delete from public.sentinel_managed_verifier_rate_windows
   where bucket=p_bucket and window_start < v_window - interval '10 minutes';
  insert into public.sentinel_managed_verifier_rate_windows (bucket,window_start,request_count)
    values (p_bucket,v_window,1)
    on conflict (bucket,window_start) do update
      set request_count = public.sentinel_managed_verifier_rate_windows.request_count + 1
      where public.sentinel_managed_verifier_rate_windows.request_count < p_limit
    returning request_count into v_count;
  return v_count is not null;
end;
$$;

create function sentinel_private.sentinel_audit_export_rate_limit_at(
  p_limit integer, p_now timestamptz
) returns boolean language plpgsql security definer set search_path = ''
as $$
begin
  return sentinel_private.sentinel_verifier_rate_limit_at('audit_export',p_limit,p_now);
end;
$$;

create function public.sentinel_audit_export_rate_limit(p_limit integer)
returns boolean language plpgsql security invoker set search_path = ''
as $$
begin
  return sentinel_private.sentinel_audit_export_rate_limit_at(
    p_limit,pg_catalog.clock_timestamp());
end;
$$;

revoke all on function
  sentinel_private.sentinel_audit_export_rate_limit_at(integer,timestamptz),
  public.sentinel_audit_export_rate_limit(integer)
  from public, anon, authenticated, service_role,
    sentinel_command_verifier, sentinel_receipt_verifier, sentinel_enrollment_verifier,
    sentinel_dispatcher, sentinel_audit_exporter;

grant execute on function
  sentinel_private.sentinel_audit_export_rate_limit_at(integer,timestamptz),
  public.sentinel_audit_export_rate_limit(integer)
  to sentinel_audit_exporter;

comment on function public.sentinel_audit_export_rate_limit(integer) is
  'ADR-0037 distributed fixed-minute audit-export request ceiling; fail-closed defensive limit only, not archival or retention policy.';
