/* 0005_sentinel_functions — what the edge functions (sentinel-bot,
   sentinel-ai, sentinel-probe) need from the database (dutiva-platform
   ADR-0024, step 5), as Press's 0004:

   - sentinel_job_locks + sentinel_acquire_lock / sentinel_release_lock: the
     lease the cron sweep (`run-all`) holds so overlapping invocations can't
     double-evaluate. An HTTP call can't hold a session advisory lock, so the
     lock is a row with an expiry.
   - sentinel_claim_ai_usage: the usage claim taken before every model call
     (VIGIL.md, model routing), atomic per person.
   - sentinel_claim_run: a member's "Run the checks" is rate-limited (one in
     ten minutes per member, six a day per organization), so no one can
     hammer the feeds or the estate.
   - sentinel_probe_budget: how many active probes an asset had in the last
     hour and its organization today (ADR-0024, decision 6: one tier-2 probe
     per asset per hour, a daily ceiling per organization), read by the gate
     from the probe log itself.
   - sentinel_purge_deleted_orgs: deletes an organization 30 days after an
     owner asked (the sweep calls it).

   All are the server's: only service_role executes them. */

-- ── The sweep's lease ───────────────────────────────────────────────────────

create table if not exists public.sentinel_job_locks (
  job text primary key,
  instance uuid not null,
  expires_at timestamptz not null
);

alter table public.sentinel_job_locks enable row level security;
revoke all on public.sentinel_job_locks from anon, authenticated;

-- True when the caller now holds the lease (free, expired, or already its own).
create or replace function public.sentinel_acquire_lock(p_job text, p_instance uuid, p_ttl_seconds integer)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_got uuid;
begin
  insert into public.sentinel_job_locks as l (job, instance, expires_at)
  values (p_job, p_instance, now() + make_interval(secs => greatest(p_ttl_seconds, 1)))
  on conflict (job) do update
     set instance = excluded.instance, expires_at = excluded.expires_at
   where l.expires_at < now() or l.instance = excluded.instance
  returning instance into v_got;
  return v_got is not null;
end;
$$;

create or replace function public.sentinel_release_lock(p_job text, p_instance uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.sentinel_job_locks where job = p_job and instance = p_instance;
$$;

-- ── The usage claim ─────────────────────────────────────────────────────────

/* {allowed:true, claim_id} or {allowed:false, scope, limit, used,
   retry_after_seconds}. Scopes: burst (this operation, the window),
   daily (requests, 24h, every operation), daily_tokens, platform_daily. A
   released claim doesn't count; a claimed one that never finalizes does
   (the fail-safe direction: over-count, never leak free calls). */
create or replace function public.sentinel_claim_ai_usage(
  p_user uuid,
  p_org uuid,
  p_operation text,
  p_route text,
  p_burst_window_seconds integer,
  p_burst_limit integer,
  p_daily_limit integer,
  p_daily_token_limit integer,
  p_platform_daily_limit integer
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_used integer;
  v_id uuid;
begin
  if p_user is null then
    return jsonb_build_object('allowed', false, 'scope', 'unauthenticated', 'limit', 0, 'used', 0,
      'retry_after_seconds', 60);
  end if;
  -- One claim at a time per person: the counts below and the insert are one step.
  perform pg_advisory_xact_lock(hashtextextended('sentinel_ai_usage:' || p_user::text, 0));

  select count(*) into v_used from public.ai_usage_claims
   where user_id = p_user and operation = p_operation and status <> 'released'
     and claimed_at > now() - make_interval(secs => p_burst_window_seconds);
  if v_used >= p_burst_limit then
    return jsonb_build_object('allowed', false, 'scope', 'burst', 'limit', p_burst_limit,
      'used', v_used, 'retry_after_seconds', p_burst_window_seconds);
  end if;

  select count(*) into v_used from public.ai_usage_claims
   where user_id = p_user and status <> 'released' and claimed_at > now() - interval '24 hours';
  if v_used >= p_daily_limit then
    return jsonb_build_object('allowed', false, 'scope', 'daily', 'limit', p_daily_limit,
      'used', v_used, 'retry_after_seconds', 3600);
  end if;

  select coalesce(sum(total_tokens), 0) into v_used from public.ai_usage_claims
   where user_id = p_user and status <> 'released' and claimed_at > now() - interval '24 hours';
  if v_used >= p_daily_token_limit then
    return jsonb_build_object('allowed', false, 'scope', 'daily_tokens', 'limit', p_daily_token_limit,
      'used', v_used, 'retry_after_seconds', 3600);
  end if;

  select count(*) into v_used from public.ai_usage_claims
   where status <> 'released' and claimed_at > now() - interval '24 hours';
  if v_used >= p_platform_daily_limit then
    return jsonb_build_object('allowed', false, 'scope', 'platform_daily', 'limit', p_platform_daily_limit,
      'used', v_used, 'retry_after_seconds', 3600);
  end if;

  insert into public.ai_usage_claims (org_id, user_id, operation, route_key)
  values (p_org, p_user, p_operation, p_route)
  returning id into v_id;
  return jsonb_build_object('allowed', true, 'claim_id', v_id);
end;
$$;

revoke all on function public.sentinel_acquire_lock(text, uuid, integer),
  public.sentinel_release_lock(text, uuid),
  public.sentinel_claim_ai_usage(uuid, uuid, text, text, integer, integer, integer, integer, integer)
  from public, anon, authenticated;
grant execute on function public.sentinel_acquire_lock(text, uuid, integer),
  public.sentinel_release_lock(text, uuid),
  public.sentinel_claim_ai_usage(uuid, uuid, text, text, integer, integer, integer, integer, integer)
  to service_role;

-- ── A member's run, rate-limited ────────────────────────────────────────────

create table if not exists public.sentinel_run_claims (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id) on delete cascade,
  user_id uuid references auth.users(id) on delete set null,
  claimed_at timestamptz not null default now()
);

create index if not exists sentinel_run_claims_org_idx
  on public.sentinel_run_claims (organization_id, claimed_at desc);

alter table public.sentinel_run_claims enable row level security;
revoke all on public.sentinel_run_claims from anon, authenticated;

-- {allowed:true} or {allowed:false, scope, retry_after_seconds}.
create or replace function public.sentinel_claim_run(p_org uuid, p_user uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_used integer;
begin
  perform pg_advisory_xact_lock(hashtextextended('sentinel_run:' || p_org::text, 0));
  select count(*) into v_used from public.sentinel_run_claims
   where organization_id = p_org and user_id = p_user and claimed_at > now() - interval '10 minutes';
  if v_used >= 1 then
    return jsonb_build_object('allowed', false, 'scope', 'member', 'retry_after_seconds', 600);
  end if;
  select count(*) into v_used from public.sentinel_run_claims
   where organization_id = p_org and claimed_at > now() - interval '24 hours';
  if v_used >= 6 then
    return jsonb_build_object('allowed', false, 'scope', 'organization', 'retry_after_seconds', 3600);
  end if;
  insert into public.sentinel_run_claims (organization_id, user_id) values (p_org, p_user);
  return jsonb_build_object('allowed', true);
end;
$$;

-- ── The probe budget, from the audit itself ─────────────────────────────────

-- {asset_hour, org_day}: active probes that ran (refusals don't count).
create or replace function public.sentinel_probe_budget(p_org uuid, p_asset uuid, p_tier smallint)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'asset_hour', (select count(*) from public.sentinel_probe_runs
                    where asset_id = p_asset and tier >= p_tier and status <> 'refused'
                      and ran_at > now() - interval '1 hour'),
    'org_day', (select count(*) from public.sentinel_probe_runs
                 where organization_id = p_org and tier >= 1 and status <> 'refused'
                   and ran_at > now() - interval '24 hours'));
$$;

-- ── Deleting an organization, 30 days on ────────────────────────────────────

create or replace function public.sentinel_purge_deleted_orgs()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_n integer;
begin
  delete from public.organizations
   where deletion_requested_at is not null and deletion_requested_at < now() - interval '30 days';
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;

revoke all on function public.sentinel_claim_run(uuid, uuid),
  public.sentinel_probe_budget(uuid, uuid, smallint), public.sentinel_purge_deleted_orgs()
  from public, anon, authenticated;
grant execute on function public.sentinel_claim_run(uuid, uuid),
  public.sentinel_probe_budget(uuid, uuid, smallint), public.sentinel_purge_deleted_orgs()
  to service_role;
