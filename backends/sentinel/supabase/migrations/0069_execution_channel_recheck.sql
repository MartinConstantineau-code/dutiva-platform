-- ADR-0037 migration 0069: a least-privilege execution-recheck principal.
-- The dispatcher preflight channel claims and carries work. This separate
-- execution-recheck boundary never claims, never returns parameters or work,
-- and only evaluates whether an already claimed command is currently ready at
-- one serialized database instant. `ready` is not network dispatch, execution,
-- device stop/rollback, data access or production connectivity.

do $$
begin
  create role sentinel_execution_verifier nologin;
exception when duplicate_object then null;
end $$;
do $$
begin
  if exists (select 1 from pg_catalog.pg_roles where rolname='authenticator') then
    execute 'grant sentinel_execution_verifier to authenticator';
  end if;
end $$;
alter role sentinel_execution_verifier noinherit;
grant usage on schema sentinel_private to sentinel_execution_verifier;

-- Execution rechecks get an isolated distributed fixed-minute bucket so they
-- cannot spend dispatcher, proof-verification or audit-export allowance. This
-- is a defensive ceiling only, not a rollout budget or WAF policy.
alter table public.sentinel_managed_verifier_rate_windows
  drop constraint if exists sentinel_managed_verifier_rate_windows_bucket_check;
alter table public.sentinel_managed_verifier_rate_windows
  add constraint sentinel_managed_verifier_rate_windows_bucket_check
  check (bucket in ('enrollment','command','receipt','dispatcher','audit_export','execution'));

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
     or p_bucket not in ('enrollment','command','receipt','dispatcher','audit_export','execution')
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

create function sentinel_private.sentinel_execution_rate_limit_at(
  p_limit integer, p_now timestamptz
) returns boolean language plpgsql security definer set search_path = ''
as $$
begin
  return sentinel_private.sentinel_verifier_rate_limit_at('execution',p_limit,p_now);
end;
$$;

create function public.sentinel_execution_rate_limit(p_limit integer)
returns boolean language plpgsql security invoker set search_path = ''
as $$
begin
  return sentinel_private.sentinel_execution_rate_limit_at(
    p_limit,pg_catalog.clock_timestamp());
end;
$$;

revoke all on function
  sentinel_private.sentinel_execution_rate_limit_at(integer,timestamptz),
  public.sentinel_execution_rate_limit(integer)
  from public, anon, authenticated, service_role,
    sentinel_command_verifier, sentinel_receipt_verifier, sentinel_enrollment_verifier,
    sentinel_dispatcher, sentinel_audit_exporter, sentinel_execution_verifier;

grant execute on function
  sentinel_private.sentinel_execution_rate_limit_at(integer,timestamptz),
  public.sentinel_execution_rate_limit(integer)
  to sentinel_execution_verifier;

comment on function public.sentinel_execution_rate_limit(integer) is
  'ADR-0037 distributed fixed-minute execution-recheck request ceiling; fail-closed defensive limit only, not rollout policy.';

-- The execution principal uses the same serialized authority-state engine as
-- the dispatcher but its own audit attribution. Unlike first dispatch, this
-- function never creates or reconciles a claim: the shared state returns
-- `current` only when a claim already exists and every authority input is
-- still current.
create function sentinel_private.sentinel_managed_execution_recheck(
  p_org uuid,p_command uuid
) returns text language plpgsql security definer set search_path=''
as $$
declare
  v_state text;
  v_outcome text;
begin
  if pg_catalog.current_setting('transaction_isolation') <> 'read committed'
    or p_org is null or p_command is null then
    return 'refused';
  end if;

  v_state := sentinel_private.sentinel_managed_dispatch_authority_state(
    p_org,p_command,false);
  if v_state='current' then
    v_outcome := 'ready';
  else
    v_outcome := 'refused';
  end if;

  perform sentinel_private.sentinel_managed_audit_append(
    p_org,p_command,'recheck_execution',v_outcome,'sentinel_execution_verifier','{}'::jsonb);
  return v_outcome;
end $$;

create function public.sentinel_managed_execution_recheck(
  p_org uuid,p_command uuid
) returns text language plpgsql security invoker set search_path=''
as $$
begin
  return sentinel_private.sentinel_managed_execution_recheck(p_org,p_command);
end;
$$;

revoke all on function
  sentinel_private.sentinel_managed_execution_recheck(uuid,uuid),
  public.sentinel_managed_execution_recheck(uuid,uuid)
  from public, anon, authenticated, service_role,
    sentinel_command_verifier, sentinel_receipt_verifier, sentinel_enrollment_verifier,
    sentinel_dispatcher, sentinel_audit_exporter, sentinel_execution_verifier;

grant execute on function
  sentinel_private.sentinel_managed_execution_recheck(uuid,uuid),
  public.sentinel_managed_execution_recheck(uuid,uuid)
  to sentinel_execution_verifier;

comment on function public.sentinel_managed_execution_recheck(uuid,uuid) is
  'ADR-0037 separate execution-channel authority recheck for an already claimed command; ready is not execution proof.';
