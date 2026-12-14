-- Server-ordered member-row replication. Device clocks are display data,
-- never conflict authority: every replicated row/tombstone receives the
-- server's monotonically increasing revision and timestamp. Writes are
-- admitted atomically through one RPC with a durable operation receipt, so a
-- retried request is replayed and a delete plus tombstone cannot split.
begin;

create sequence if not exists public.invest_sync_revision_seq;

-- ---------- server revisions ----------------------------------------------
alter table public.invest_watchlist
  add column if not exists sync_revision bigint;
alter table public.invest_recurring_contributions
  add column if not exists sync_revision bigint;
alter table public.invest_stress_scenarios
  add column if not exists sync_revision bigint;
alter table public.invest_sync_tombstones
  add column if not exists sync_revision bigint;

update public.invest_watchlist
   set sync_revision = nextval('public.invest_sync_revision_seq')
 where sync_revision is null;
update public.invest_recurring_contributions
   set sync_revision = nextval('public.invest_sync_revision_seq')
 where sync_revision is null;
update public.invest_stress_scenarios
   set sync_revision = nextval('public.invest_sync_revision_seq')
 where sync_revision is null;
update public.invest_sync_tombstones
   set sync_revision = nextval('public.invest_sync_revision_seq')
 where sync_revision is null;

alter table public.invest_watchlist
  alter column sync_revision set not null;
alter table public.invest_recurring_contributions
  alter column sync_revision set not null;
alter table public.invest_stress_scenarios
  alter column sync_revision set not null;
alter table public.invest_sync_tombstones
  alter column sync_revision set not null;

create or replace function public.invest_row_sync_stamp()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  -- Caller-supplied stamps are never authority. The trigger also covers
  -- legacy direct PostgREST writes during the client cutover.
  new.updated_at := now();
  new.sync_revision := nextval('public.invest_sync_revision_seq');
  return new;
end;
$$;

create or replace function public.invest_tombstone_sync_stamp()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.deleted_at := now();
  new.sync_revision := nextval('public.invest_sync_revision_seq');
  return new;
end;
$$;

drop trigger if exists invest_tombstones_sync_stamp on public.invest_sync_tombstones;
create trigger invest_tombstones_sync_stamp
  before insert or update on public.invest_sync_tombstones
  for each row execute function public.invest_tombstone_sync_stamp();

-- ---------- durable operation receipts ------------------------------------
create table if not exists public.invest_sync_operations (
  user_id uuid not null references auth.users (id) on delete cascade,
  operation_id uuid not null,
  coll text not null check (coll in (
    'invest_watchlist',
    'invest_recurring_contributions',
    'invest_stress_scenarios'
  )),
  row_id uuid not null,
  result jsonb not null,
  created_at timestamptz not null default now(),
  primary key (user_id, operation_id)
);

alter table public.invest_sync_operations enable row level security;

drop policy if exists invest_sync_operations_select on public.invest_sync_operations;
create policy invest_sync_operations_select on public.invest_sync_operations
  for select using ((select auth.uid()) = user_id and (select invest_has_access()));

revoke insert, update, delete on public.invest_sync_operations from anon, authenticated;

-- ---------- atomic admission ------------------------------------------------
create or replace function public.invest_row_sync_write(
  p_operation_id uuid,
  p_table text,
  p_row_id uuid,
  p_op text,
  p_body jsonb
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user uuid;
  v_existing jsonb;
  v_revision bigint;
  v_result jsonb;
begin
  v_user := auth.uid();
  if v_user is null or not public.invest_has_access() then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_table not in ('invest_watchlist', 'invest_recurring_contributions', 'invest_stress_scenarios')
     or p_op not in ('upsert', 'delete') then
    raise exception 'bad_sync_write' using errcode = '22023';
  end if;

  -- Serialize retries of the same operation for this member, then return the
  -- durable receipt if the first attempt already committed.
  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));
  select result into v_existing
    from public.invest_sync_operations
   where user_id = v_user and operation_id = p_operation_id;
  if found then
    return v_existing;
  end if;

  if p_op = 'upsert' then
    -- A later admitted upsert supersedes an earlier tombstone in the same
    -- transaction; no resurrected or half-written state is visible.
    delete from public.invest_sync_tombstones
     where user_id = v_user and coll = p_table and row_id = p_row_id::text;

    if p_table = 'invest_watchlist' then
      insert into public.invest_watchlist (id, user_id, asset_class, symbol, created_at)
      values (
        p_row_id,
        v_user,
        nullif(p_body ->> 'asset_class', ''),
        nullif(p_body ->> 'symbol', ''),
        now()
      )
      on conflict (id) do update set
        asset_class = excluded.asset_class,
        symbol = excluded.symbol
        where public.invest_watchlist.user_id = v_user
      returning sync_revision into v_revision;
    elsif p_table = 'invest_recurring_contributions' then
      insert into public.invest_recurring_contributions (
        id, user_id, account_id, amount, cadence, next_run_on, enabled, anchor_day, created_at
      ) values (
        p_row_id,
        v_user,
        nullif(p_body ->> 'account_id', '')::uuid,
        nullif(p_body ->> 'amount', '')::numeric,
        nullif(p_body ->> 'cadence', ''),
        nullif(p_body ->> 'next_run_on', '')::date,
        coalesce(nullif(p_body ->> 'enabled', '')::boolean, true),
        nullif(p_body ->> 'anchor_day', '')::smallint,
        now()
      )
      on conflict (id) do update set
        account_id = excluded.account_id,
        amount = excluded.amount,
        cadence = excluded.cadence,
        next_run_on = excluded.next_run_on,
        enabled = excluded.enabled,
        anchor_day = excluded.anchor_day
        where public.invest_recurring_contributions.user_id = v_user
      returning sync_revision into v_revision;
    else
      insert into public.invest_stress_scenarios (id, user_id, name, shocks, created_at)
      values (
        p_row_id,
        v_user,
        nullif(p_body ->> 'name', ''),
        coalesce(p_body -> 'shocks', '[]'::jsonb),
        now()
      )
      on conflict (id) do update set
        name = excluded.name,
        shocks = excluded.shocks
        where public.invest_stress_scenarios.user_id = v_user
      returning sync_revision into v_revision;
    end if;

    if v_revision is null then
      -- The id belongs to another member. RLS still applies to every direct
      -- path; this definer path refuses the cross-tenant collision explicitly.
      raise exception 'access_denied' using errcode = '42501';
    end if;
  else
    if p_table = 'invest_watchlist' then
      delete from public.invest_watchlist where id = p_row_id and user_id = v_user;
    elsif p_table = 'invest_recurring_contributions' then
      delete from public.invest_recurring_contributions where id = p_row_id and user_id = v_user;
    else
      delete from public.invest_stress_scenarios where id = p_row_id and user_id = v_user;
    end if;

    insert into public.invest_sync_tombstones (user_id, coll, row_id, deleted_at)
    values (v_user, p_table, p_row_id::text, now())
    on conflict (user_id, coll, row_id) do update set deleted_at = now()
    returning sync_revision into v_revision;
  end if;

  v_result := jsonb_build_object(
    'result', 'ok',
    'revision', v_revision,
    'table', p_table,
    'row_id', p_row_id
  );
  insert into public.invest_sync_operations (user_id, operation_id, coll, row_id, result)
  values (v_user, p_operation_id, p_table, p_row_id, v_result);
  return v_result;
end;
$$;

revoke execute on function public.invest_row_sync_write(uuid, text, uuid, text, jsonb)
  from public, anon, authenticated;
grant execute on function public.invest_row_sync_write(uuid, text, uuid, text, jsonb)
  to authenticated;

comment on function public.invest_row_sync_write(uuid, text, uuid, text, jsonb) is
  'Atomic idempotent server-ordered upsert/delete admission for replicated Invest member rows.';

commit;
