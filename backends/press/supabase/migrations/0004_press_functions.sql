/* 0004_press_functions — what the edge functions (press-ai, press-desk) need
   from the database and the port could not do without:

   - press_orgs.website: the organization's own site, so a GEO check can tell
     `cited` (the answer links the brand's domain) from `mentioned` (named,
     no link). Empty means the check can only find `mentioned`/`absent`.
   - press_job_locks + press_acquire_lock / press_release_lock: the lease the
     cron sweep (`run-all`) holds so overlapping invocations can't
     double-ingest (DESK.md, "one advisory lock, TTL ~5min"). An HTTP call
     can't hold a session advisory lock, so the lock is a row with an expiry.
   - press_claim_ai_usage: the usage claim taken before every model call
     (ASSISTANT.md, model routing), atomic per person — a burst can't race
     past the check the way a select-then-insert can. Finalized by the
     function after the call (status, tokens, finalized_at).

   All three are the server's: only service_role executes them. */

alter table public.press_orgs
  add column if not exists website text not null default ''
  check (website = '' or website ~* '^https?://[^\s/]+');

-- ── The sweep's lease ───────────────────────────────────────────────────────

create table if not exists public.press_job_locks (
  job text primary key,
  instance uuid not null,
  expires_at timestamptz not null
);

alter table public.press_job_locks enable row level security;
revoke all on public.press_job_locks from anon, authenticated;

-- True when the caller now holds the lease (free, expired, or already its own).
create or replace function public.press_acquire_lock(p_job text, p_instance uuid, p_ttl_seconds integer)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_got uuid;
begin
  insert into public.press_job_locks as l (job, instance, expires_at)
  values (p_job, p_instance, now() + make_interval(secs => greatest(p_ttl_seconds, 1)))
  on conflict (job) do update
     set instance = excluded.instance, expires_at = excluded.expires_at
   where l.expires_at < now() or l.instance = excluded.instance
  returning instance into v_got;
  return v_got is not null;
end;
$$;

create or replace function public.press_release_lock(p_job text, p_instance uuid)
returns void
language sql
security definer
set search_path = public
as $$
  delete from public.press_job_locks where job = p_job and instance = p_instance;
$$;

-- ── The usage claim ─────────────────────────────────────────────────────────

/* {allowed:true, claim_id} or {allowed:false, scope, limit, used,
   retry_after_seconds}. Scopes: burst (this operation, the window),
   daily (requests, 24h, every operation), daily_tokens, platform_daily. A
   released claim doesn't count; a claimed one that never finalizes does
   (the fail-safe direction: over-count, never leak free calls). */
create or replace function public.press_claim_ai_usage(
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
set search_path = public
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
  perform pg_advisory_xact_lock(hashtextextended('press_ai_usage:' || p_user::text, 0));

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

revoke all on function public.press_acquire_lock(text, uuid, integer),
  public.press_release_lock(text, uuid),
  public.press_claim_ai_usage(uuid, uuid, text, text, integer, integer, integer, integer, integer)
  from public, anon, authenticated;
grant execute on function public.press_acquire_lock(text, uuid, integer),
  public.press_release_lock(text, uuid),
  public.press_claim_ai_usage(uuid, uuid, text, text, integer, integer, integer, integer, integer)
  to service_role;
