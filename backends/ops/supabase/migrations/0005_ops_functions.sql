/* 0005_ops_functions — what Helm's server (ops-ai) and the sweep (ops-sweep)
   need from the database (build step 5; dutiva-platform ADR-0023, decisions
   5 and 1; Press's 0004 for the lease and the usage claim; HR's 0249 for an
   organization's closing):

   - ops_job_locks + ops_acquire_lock / ops_release_lock: the lease the
     sweep's `run-all` holds, so two overlapping runs never both write. An
     HTTP call can't hold a session advisory lock, so the lease is a row
     with an expiry.
   - ops_claim_ai_usage: the usage claim taken before every model call,
     atomic per person; ops-ai finalizes it after the call.
   - tasks.recurrence_of: the task a recurring task's next instance follows
     (one successor at most, so the sweep never stacks instances), and
     tasks_filing_uniq: a filing materializes one task.
   - helm_messages.feedback / feedback_reason: a member's rating of a reply
     (written by ops-ai, which checks the message is theirs).
   - helm_proposals.result: what an executed proposal wrote, or why it
     failed. Moving a proposal to `confirmed`, `executed` or `failed` is the
     server's (ops-ai's confirm); a member dismisses (`proposal_by_server`).
   - Closing an organization (self-serve leaving, as HR's 0249): an owner
     asks with the organization's name typed; it closes at once to every
     member (the reach helpers answer as for a non-member) and the sweep
     purges it 30 days later unless an owner cancels first. The purge
     deletes the organization (every row keyed to it cascades), unlinks its
     usage rows and keeps a tombstone (its id and the two dates).

   Everything here is the server's but ops_close_org and ops_cancel_close,
   which an owner calls; only service_role executes the rest. */

-- ── The sweep's lease ───────────────────────────────────────────────────────

create table if not exists public.ops_job_locks (
  job text primary key,
  instance uuid not null,
  expires_at timestamptz not null
);

alter table public.ops_job_locks enable row level security;
revoke all on public.ops_job_locks from anon, authenticated;

-- True when the caller now holds the lease (free, expired, or already its own).
create or replace function public.ops_acquire_lock(p_job text, p_instance uuid, p_ttl_seconds integer)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_got uuid;
begin
  insert into public.ops_job_locks as l (job, instance, expires_at)
  values (p_job, p_instance, now() + make_interval(secs => greatest(p_ttl_seconds, 1)))
  on conflict (job) do update
     set instance = excluded.instance, expires_at = excluded.expires_at
   where l.expires_at < now() or l.instance = excluded.instance
  returning instance into v_got;
  return v_got is not null;
end;
$$;

create or replace function public.ops_release_lock(p_job text, p_instance uuid)
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.ops_job_locks where job = p_job and instance = p_instance;
$$;

-- ── The usage claim ─────────────────────────────────────────────────────────

/* {allowed:true, claim_id} or {allowed:false, scope, limit, used,
   retry_after_seconds}. Scopes: burst (this operation, the window), daily
   (requests, 24h, every operation), daily_tokens, platform_daily. A
   released claim doesn't count; a claimed one that never finalizes does
   (over-count, never leak free calls). */
create or replace function public.ops_claim_ai_usage(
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
begin
  if p_user is null then
    return jsonb_build_object('allowed', false, 'scope', 'unauthenticated', 'limit', 0, 'used', 0,
      'retry_after_seconds', 60);
  end if;
  -- One claim at a time per person: the counts below and the insert are one step.
  perform pg_advisory_xact_lock(hashtextextended('ops_ai_usage:' || p_user::text, 0));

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

-- ── Recurrence and filings: one successor, one task ─────────────────────────

alter table public.tasks add column if not exists recurrence_of uuid;
alter table public.tasks add constraint tasks_recurrence_of_fk foreign key (organization_id, recurrence_of)
  references public.tasks(organization_id, id) on delete set null (recurrence_of);
alter table public.tasks add constraint tasks_recurrence_not_self check (recurrence_of is null or recurrence_of <> id);
create unique index if not exists tasks_recurrence_of_uniq on public.tasks (recurrence_of)
  where recurrence_of is not null;
create unique index if not exists tasks_filing_uniq on public.tasks (organization_id, source_id)
  where source_type = 'filing';

-- ── Helm: feedback, a proposal's result, who moves a proposal ───────────────

alter table public.helm_messages
  add column if not exists feedback smallint check (feedback is null or feedback in (-1, 1)),
  add column if not exists feedback_reason text check (feedback_reason is null or length(feedback_reason) <= 80);

alter table public.helm_proposals
  add column if not exists result jsonb not null default '{}'::jsonb check (jsonb_typeof(result) = 'object');

/* proposed → confirmed | dismissed; confirmed → executed | failed; nothing
   else. A member (a request with auth.uid()) only dismisses: confirming is
   ops-ai's confirm-proposal, which checks the confirmer's tier and runs the
   tool under their own session, and it alone records the outcome. */
create or replace function public.ops_proposal_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.status is distinct from old.status then
    if not ((old.status = 'proposed' and new.status in ('confirmed','dismissed'))
            or (old.status = 'confirmed' and new.status in ('executed','failed'))) then
      raise exception 'proposal_transition' using errcode = 'P0001';
    end if;
    if auth.uid() is not null and new.status <> 'dismissed' then
      raise exception 'proposal_by_server' using errcode = 'P0001';
    end if;
    if old.status = 'proposed' then
      new.decided_at := now();
    else
      new.decided_at := old.decided_at;
    end if;
  else
    new.decided_at := old.decided_at;
  end if;
  return new;
end;
$$;

-- ── Closing an organization ─────────────────────────────────────────────────

alter table public.organizations
  add column if not exists closing_requested_at timestamptz,
  add column if not exists closing_requested_by uuid references auth.users(id) on delete set null,
  add column if not exists purge_after timestamptz;
alter table public.organizations add constraint organizations_closing_pair
  check ((closing_requested_at is null) = (purge_after is null));

create index if not exists organizations_purge_after_idx on public.organizations (purge_after)
  where purge_after is not null;

-- The tombstone: that an organization was purged, and when; nothing else.
create table if not exists public.ops_org_deletions (
  id uuid primary key,  -- the organization's id
  requested_at timestamptz not null,
  purged_at timestamptz not null default now()
);

alter table public.ops_org_deletions enable row level security;
revoke all on public.ops_org_deletions from anon, authenticated;

-- 0002's reach helpers, each with one more clause: a closing organization
-- opens to no member (as for an expired one, the door still lists it).
create or replace function public.ops_org_open(p_org uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.organizations o
                  where o.id = p_org and o.closing_requested_at is null);
$$;

create or replace function public.ops_role(p_org uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select m.role from public.organization_members m
   where m.organization_id = p_org and m.user_id = auth.uid()
     and (m.access_expires_at is null or m.access_expires_at > now())
     and public.ops_org_open(p_org);
$$;

create or replace function public.ops_member_id(p_org uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select m.id from public.organization_members m
   where m.organization_id = p_org and m.user_id = auth.uid()
     and (m.access_expires_at is null or m.access_expires_at > now())
     and public.ops_org_open(p_org);
$$;

create or replace function public.can_reach_module(p_org uuid, p_module text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_module in ('relationships','work','records','finance','governance')
     and public.ops_org_open(p_org)
     and exists (
       select 1 from public.organization_members m
        where m.organization_id = p_org and m.user_id = auth.uid()
          and (m.access_expires_at is null or m.access_expires_at > now())
          and (m.role <> 'consultant' or p_module = any (m.granted_modules)));
$$;

create or replace function public.can_write_module(p_org uuid, p_module text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_module in ('relationships','work','records','finance','governance')
     and public.ops_org_open(p_org)
     and exists (
       select 1 from public.organization_members m
        where m.organization_id = p_org and m.user_id = auth.uid()
          and (m.access_expires_at is null or m.access_expires_at > now())
          and case m.role
                when 'viewer' then false
                when 'consultant' then p_module = any (m.granted_modules)
                else public.ops_role_rank(m.role) >= public.ops_module_floor(p_module, 'write')
              end);
$$;

create or replace function public.can_delete_module(p_org uuid, p_module text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_module in ('relationships','work','records','finance','governance')
     and public.ops_org_open(p_org)
     and exists (
       select 1 from public.organization_members m
        where m.organization_id = p_org and m.user_id = auth.uid()
          and (m.access_expires_at is null or m.access_expires_at > now())
          and m.role not in ('consultant','viewer')
          and public.ops_role_rank(m.role) >= public.ops_module_floor(p_module, 'delete'));
$$;

/* The door's read, as 0003's, plus `closing` and `purge_after`: a closing
   organization stays listed (its name kept) so an owner can cancel, and its
   records are out of reach. */
create or replace function public.ops_memberships()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'organization_id', o.id,
           'member_id', m.id,
           'name', o.name,
           'legal_name', case when m.access_expires_at is not null and m.access_expires_at <= now()
                              then '' else o.legal_name end,
           'country', case when m.access_expires_at is not null and m.access_expires_at <= now()
                           then '' else o.country end,
           'default_locale', case when m.access_expires_at is not null and m.access_expires_at <= now()
                                  then '' else o.default_locale end,
           'role', m.role,
           'granted_modules', to_jsonb(m.granted_modules),
           'access_expires_at', m.access_expires_at,
           'expired', m.access_expires_at is not null and m.access_expires_at <= now(),
           'closing', o.closing_requested_at is not null,
           'purge_after', o.purge_after)
         order by o.name, o.id), '[]'::jsonb)
    from public.organization_members m
    join public.organizations o on o.id = m.organization_id
   where m.user_id = auth.uid();
$$;

-- An owner of the organization, whether or not it is closing (owners never expire).
create or replace function public.ops_is_owner(p_org uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.organization_members m
                  where m.organization_id = p_org and m.user_id = auth.uid() and m.role = 'owner');
$$;

/* An owner closes the organization, typing its name (trimmed, any case).
   {purge_after} or {error}: not_allowed (not an owner of it),
   already_closing, wrong_name. It closes at once to every member; the sweep
   purges it once `purge_after` (30 days) has passed. */
create or replace function public.ops_close_org(p_org uuid, p_confirm_name text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_org record;
  v_after timestamptz := now() + interval '30 days';
begin
  if auth.uid() is null or not public.ops_is_owner(p_org) then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  select id, name, closing_requested_at into v_org from public.organizations where id = p_org for update;
  if v_org.id is null then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  if v_org.closing_requested_at is not null then
    return jsonb_build_object('error', 'already_closing');
  end if;
  if lower(btrim(coalesce(p_confirm_name, ''))) <> lower(btrim(v_org.name)) then
    return jsonb_build_object('error', 'wrong_name');
  end if;
  update public.organizations
     set closing_requested_at = now(), closing_requested_by = auth.uid(), purge_after = v_after
   where id = p_org;
  return jsonb_build_object('purge_after', v_after);
end;
$$;

/* An owner takes the closing back while there is time. {} or {error}:
   not_allowed, not_closing, too_late (purge_after has passed). */
create or replace function public.ops_cancel_close(p_org uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_org record;
begin
  if auth.uid() is null or not public.ops_is_owner(p_org) then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  select id, closing_requested_at, purge_after into v_org from public.organizations where id = p_org for update;
  if v_org.id is null then
    return jsonb_build_object('error', 'not_allowed');
  end if;
  if v_org.closing_requested_at is null then
    return jsonb_build_object('error', 'not_closing');
  end if;
  if v_org.purge_after <= now() then
    return jsonb_build_object('error', 'too_late');
  end if;
  update public.organizations
     set closing_requested_at = null, closing_requested_by = null, purge_after = null
   where id = p_org;
  return '{}'::jsonb;
end;
$$;

-- The sweep's list: closing organizations whose 30 days have run, oldest first.
create or replace function public.ops_orgs_due_for_purge()
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select o.id from public.organizations o
   where o.closing_requested_at is not null and o.purge_after <= now()
   order by o.purge_after, o.id
   limit 20;
$$;

/* Deletes a due organization: every row keyed to it goes with it (each
   organization_id references organizations on delete cascade), its usage
   rows lose the link (they carry no body), and a tombstone stays. {} or
   {error: not_due}. The sweep removes its stored files first. */
create or replace function public.ops_purge_org(p_org uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_requested timestamptz;
begin
  select closing_requested_at into v_requested from public.organizations
   where id = p_org and closing_requested_at is not null and purge_after <= now()
   for update;
  if v_requested is null then
    return jsonb_build_object('error', 'not_due');
  end if;
  update public.ai_telemetry_events set org_id = null where org_id = p_org;
  update public.ai_usage_claims set org_id = null where org_id = p_org;
  delete from public.organizations where id = p_org;
  insert into public.ops_org_deletions (id, requested_at) values (p_org, v_requested)
  on conflict (id) do nothing;
  return '{}'::jsonb;
end;
$$;

-- ── Grants ──────────────────────────────────────────────────────────────────

revoke all on function public.ops_acquire_lock(text, uuid, integer),
  public.ops_release_lock(text, uuid),
  public.ops_claim_ai_usage(uuid, uuid, text, text, integer, integer, integer, integer, integer),
  public.ops_org_open(uuid), public.ops_is_owner(uuid),
  public.ops_close_org(uuid, text), public.ops_cancel_close(uuid),
  public.ops_orgs_due_for_purge(), public.ops_purge_org(uuid)
  from public, anon, authenticated;
grant execute on function public.ops_acquire_lock(text, uuid, integer),
  public.ops_release_lock(text, uuid),
  public.ops_claim_ai_usage(uuid, uuid, text, text, integer, integer, integer, integer, integer),
  public.ops_orgs_due_for_purge(), public.ops_purge_org(uuid)
  to service_role;
grant execute on function public.ops_close_org(uuid, text), public.ops_cancel_close(uuid)
  to authenticated;
