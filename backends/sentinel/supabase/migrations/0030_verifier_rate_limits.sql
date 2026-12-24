-- ADR-0037 migration 0030: distributed fixed-minute verifier ceilings.
-- Instance-local limiters reset on every edge isolate or restart. These small
-- database counters are shared defensive ceilings for the non-deployed
-- verifier endpoints; they are not production rollout budgets or WAF policy.

create table public.sentinel_managed_verifier_rate_windows (
  bucket text not null check (bucket in ('enrollment','command','receipt')),
  window_start timestamptz not null,
  request_count bigint not null check (request_count > 0),
  primary key (bucket,window_start)
);
alter table public.sentinel_managed_verifier_rate_windows enable row level security;
revoke all on public.sentinel_managed_verifier_rate_windows
  from public, anon, authenticated, service_role,
    sentinel_command_verifier, sentinel_receipt_verifier, sentinel_enrollment_verifier;

-- The timestamped implementation keeps SQL regression tests deterministic;
-- the public RPCs always use the database clock. One row per bucket/minute
-- and a conditional conflict update make concurrent edge instances share the
-- same count without rewriting a row that has already reached the ceiling.
create function sentinel_private.sentinel_verifier_rate_limit_at(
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
     or p_bucket is null or p_bucket not in ('enrollment','command','receipt')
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

-- The generic implementation stays internal. Role-specific private wrappers
-- pin the bucket before the invoker-wrapper RPCs expose the ceiling, so one
-- verifier role cannot consume another endpoint's allowance even if private
-- schema exposure is ever misconfigured.
create function sentinel_private.sentinel_enrollment_rate_limit_at(
  p_limit integer, p_now timestamptz
) returns boolean language plpgsql security definer set search_path = ''
as $$
begin
  return sentinel_private.sentinel_verifier_rate_limit_at('enrollment',p_limit,p_now);
end;
$$;

create function sentinel_private.sentinel_command_rate_limit_at(
  p_limit integer, p_now timestamptz
) returns boolean language plpgsql security definer set search_path = ''
as $$
begin
  return sentinel_private.sentinel_verifier_rate_limit_at('command',p_limit,p_now);
end;
$$;

create function sentinel_private.sentinel_receipt_rate_limit_at(
  p_limit integer, p_now timestamptz
) returns boolean language plpgsql security definer set search_path = ''
as $$
begin
  return sentinel_private.sentinel_verifier_rate_limit_at('receipt',p_limit,p_now);
end;
$$;

create function public.sentinel_enrollment_rate_limit(p_limit integer)
returns boolean language plpgsql security invoker set search_path = ''
as $$
begin
  return sentinel_private.sentinel_enrollment_rate_limit_at(
    p_limit,pg_catalog.clock_timestamp());
end;
$$;

create function public.sentinel_command_rate_limit(p_limit integer)
returns boolean language plpgsql security invoker set search_path = ''
as $$
begin
  return sentinel_private.sentinel_command_rate_limit_at(
    p_limit,pg_catalog.clock_timestamp());
end;
$$;

create function public.sentinel_receipt_rate_limit(p_limit integer)
returns boolean language plpgsql security invoker set search_path = ''
as $$
begin
  return sentinel_private.sentinel_receipt_rate_limit_at(
    p_limit,pg_catalog.clock_timestamp());
end;
$$;

revoke all on function
  sentinel_private.sentinel_verifier_rate_limit_at(text,integer,timestamptz),
  sentinel_private.sentinel_enrollment_rate_limit_at(integer,timestamptz),
  sentinel_private.sentinel_command_rate_limit_at(integer,timestamptz),
  sentinel_private.sentinel_receipt_rate_limit_at(integer,timestamptz),
  public.sentinel_enrollment_rate_limit(integer),
  public.sentinel_command_rate_limit(integer),
  public.sentinel_receipt_rate_limit(integer)
  from public, anon, authenticated, service_role,
    sentinel_command_verifier, sentinel_receipt_verifier, sentinel_enrollment_verifier;

grant execute on function
  sentinel_private.sentinel_enrollment_rate_limit_at(integer,timestamptz),
  public.sentinel_enrollment_rate_limit(integer)
  to sentinel_enrollment_verifier;
grant execute on function
  sentinel_private.sentinel_command_rate_limit_at(integer,timestamptz),
  public.sentinel_command_rate_limit(integer)
  to sentinel_command_verifier;
grant execute on function
  sentinel_private.sentinel_receipt_rate_limit_at(integer,timestamptz),
  public.sentinel_receipt_rate_limit(integer)
  to sentinel_receipt_verifier;

comment on table public.sentinel_managed_verifier_rate_windows is
  'ADR-0037 shared fixed-minute verifier request counters; operational protection only, not authority.';
comment on function public.sentinel_enrollment_rate_limit(integer) is
  'ADR-0037 distributed fixed-minute enrollment request ceiling for the dedicated enrollment verifier; fail-closed defensive limit only.';
comment on function public.sentinel_command_rate_limit(integer) is
  'ADR-0037 distributed fixed-minute command-verifier request ceiling; fail-closed defensive limit only.';
comment on function public.sentinel_receipt_rate_limit(integer) is
  'ADR-0037 distributed fixed-minute receipt-verifier request ceiling; fail-closed defensive limit only.';
