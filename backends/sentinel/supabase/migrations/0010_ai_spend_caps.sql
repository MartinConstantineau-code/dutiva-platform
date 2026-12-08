-- 0010: organization AI spend caps and cost telemetry for Sentinel.
--
-- The existing claim/telemetry ledger already writes one row for every model
-- call. This migration makes that ledger answer the spend question directly:
-- UTC day on every usage row, an organization daily token ceiling Martin can
-- raise per organization, and cost fields the edge stamps from provider price
-- metadata when that metadata exists. The default 100,000 tokens per
-- organization per UTC day is deliberately conservative while cloud AI is off.

alter table public.organizations
  add column if not exists ai_daily_token_cap integer not null default 100000;
alter table public.organizations
  drop constraint if exists organizations_ai_daily_token_cap_check;
alter table public.organizations
  add constraint organizations_ai_daily_token_cap_check check (ai_daily_token_cap > 0);

alter table public.ai_usage_claims
  add column if not exists day date not null default ((timezone('utc', now()))::date);
alter table public.ai_telemetry_events
  add column if not exists day date not null default ((timezone('utc', now()))::date),
  add column if not exists cost_ccy text,
  add column if not exists cost_state text check (cost_state in ('ok','unpriced','unknown'));

create index if not exists ai_usage_claims_org_day_idx
  on public.ai_usage_claims (org_id, day) where status <> 'released';
create index if not exists ai_telemetry_events_org_day_idx
  on public.ai_telemetry_events (org_id, day);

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
  v_used bigint;
  v_id uuid;
  v_org_cap integer;
  v_today date := (timezone('utc', now()))::date;
begin
  if p_user is null then
    return jsonb_build_object('allowed', false, 'scope', 'unauthenticated', 'limit', 0, 'used', 0,
      'retry_after_seconds', 60);
  end if;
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

  if p_org is not null then
    select ai_daily_token_cap into v_org_cap
      from public.organizations
     where id = p_org;
    if v_org_cap is not null then
      select coalesce(sum(total_tokens), 0) into v_used
        from public.ai_usage_claims
       where org_id = p_org
         and day = v_today
         and status <> 'released';
      if v_used >= v_org_cap then
        return jsonb_build_object('allowed', false, 'scope', 'org_daily_tokens', 'limit', v_org_cap,
          'used', v_used, 'retry_after_seconds', 3600);
      end if;
    end if;
  end if;

  select count(*) into v_used from public.ai_usage_claims
   where status <> 'released' and claimed_at > now() - interval '24 hours';
  if v_used >= p_platform_daily_limit then
    return jsonb_build_object('allowed', false, 'scope', 'platform_daily', 'limit', p_platform_daily_limit,
      'used', v_used, 'retry_after_seconds', 3600);
  end if;

  insert into public.ai_usage_claims (org_id, user_id, operation, route_key, day)
  values (p_org, p_user, p_operation, p_route, v_today)
  returning id into v_id;
  return jsonb_build_object('allowed', true, 'claim_id', v_id);
end;
$$;

revoke all on function public.sentinel_claim_ai_usage(uuid, uuid, text, text, integer, integer, integer, integer, integer) from public, anon, authenticated;
grant execute on function public.sentinel_claim_ai_usage(uuid, uuid, text, text, integer, integer, integer, integer, integer) to service_role;
