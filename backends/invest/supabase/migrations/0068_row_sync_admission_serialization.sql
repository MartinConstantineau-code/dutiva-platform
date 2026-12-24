-- Serialize independent admissions for one member row and keep legacy direct
-- writes inside the same tombstone boundary. Exact operation retry still
-- returns before the row lock; a new delete and upsert cannot overlap in a
-- way that produces a row plus its tombstone, a state matching no serial
-- server admission order. Table triggers make the same row/tombstone pair
-- atomic for direct cutover writes, while the RPC keeps absent-row delete
-- evidence itself.

-- Tombstones are ordering evidence. Legacy cutover clients still upsert them
-- directly after a row delete, so INSERT/UPDATE remain member paths; the
-- server trigger owns their time and revision and keeps identity immutable.
-- Direct DELETE stays closed because erasing a tombstone is not a legacy
-- write needed by those clients and would destroy ordering evidence.
drop policy if exists invest_sync_tombstones_insert on public.invest_sync_tombstones;
create policy invest_sync_tombstones_insert on public.invest_sync_tombstones
  for insert with check ((select auth.uid()) = user_id and (select invest_has_access()));
drop policy if exists invest_sync_tombstones_update on public.invest_sync_tombstones;
create policy invest_sync_tombstones_update on public.invest_sync_tombstones
  for update using ((select auth.uid()) = user_id and (select invest_has_access()))
  with check ((select auth.uid()) = user_id and (select invest_has_access()));
drop policy if exists invest_sync_tombstones_delete on public.invest_sync_tombstones;

create or replace function public.invest_tombstone_sync_stamp()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_user uuid;
  v_coll text;
  v_row_key text;
  v_row_present boolean;
begin
  -- Legacy clients send a tombstone upsert as a separate follow-up after a
  -- direct row delete. Join the same row admission protocol before deciding
  -- whether that follow-up is still current. If a later upsert already
  -- restored the row, the late tombstone write is a successful no-op rather
  -- than evidence that would recreate the impossible row-plus-tombstone state.
  if tg_op = 'INSERT' then
    v_user := new.user_id;
    v_coll := new.coll;
    v_row_key := new.row_id;
  else
    v_user := old.user_id;
    v_coll := old.coll;
    v_row_key := old.row_id;
  end if;
  begin
    v_row_key := v_row_key::uuid::text;
  exception when invalid_text_representation then
    -- A malformed legacy row key cannot match a live UUID row; keep it as
    -- written so the ledger schema remains compatible with existing rows.
    null;
  end;
  -- Keep a valid UUID key in the same canonical text form used by the row
  -- tables. Admission already treats case variants as one row; storing the
  -- canonical form is what lets later row writes retire the evidence.
  if tg_op = 'INSERT' then
    new.row_id := v_row_key;
  end if;
  perform pg_advisory_xact_lock(hashtext(v_user::text || ':member-row:' || v_coll || ':' || v_row_key));
  execute format('select exists(select 1 from public.%I where user_id = $1 and id::text = $2)', v_coll)
    into v_row_present
    using v_user, v_row_key;
  if v_row_present then
    return null;
  end if;

  -- A legacy upsert may refresh deletion evidence, but it cannot move that
  -- evidence to another row. Time and revision always remain server-written.
  if tg_op = 'UPDATE' then
    new.user_id := old.user_id;
    new.coll := old.coll;
    new.row_id := old.row_id;
  end if;
  new.deleted_at := now();
  new.sync_revision := nextval('public.invest_sync_revision_seq');
  return new;
end;
$$;

create or replace function public.invest_row_sync_stamp()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  -- A speculative INSERT has no existing row lock. Join admission before its
  -- sequence allocation rather than relying on alphabetical trigger order;
  -- UPDATE already waits for the existing row before its stamp is assigned.
  if tg_op = 'INSERT' then
    perform pg_advisory_xact_lock(hashtext(new.user_id::text || ':member-row:' || tg_table_name || ':' || new.id::text));
  end if;
  new.updated_at := now();
  new.sync_revision := nextval('public.invest_sync_revision_seq');
  return new;
end;
$$;

create or replace function public.invest_row_sync_admit_insert()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  -- A direct INSERT has no existing row lock to serialize a never-present
  -- create against an RPC delete. Take the same row admission lock before
  -- speculative insertion, then retire any superseded tombstone atomically.
  -- The row-stamp trigger independently reacquires it before sequence
  -- allocation, so correctness does not depend on alphabetical trigger
  -- order. RPC admissions already hold this lock; reacquiring it in the same
  -- transaction is a no-op. UPDATE acts on an existing row lock; DELETE
  -- joins the admission protocol in its own BEFORE trigger.
  perform pg_advisory_xact_lock(hashtext(new.user_id::text || ':member-row:' || tg_table_name || ':' || new.id::text));
  delete from public.invest_sync_tombstones
   where user_id = new.user_id
     and coll = tg_table_name
     and row_id = new.id::text;
  return new;
end;
$$;

create or replace function public.invest_row_sync_admit_delete()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  -- Legacy direct deletes join the same admission protocol before the row
  -- mutation. Keeping one lock order prevents an upsert from waiting behind
  -- a delete after the upsert's server revision was already allocated.
  perform pg_advisory_xact_lock(hashtext(old.user_id::text || ':member-row:' || tg_table_name || ':' || old.id::text));
  return old;
end;
$$;

-- Write-complete retirement is deliberately repeated after INSERT/UPDATE:
-- PostgreSQL does not rerun a BEFORE INSERT trigger after an ON CONFLICT
-- upsert waits behind a concurrent delete.
create or replace function public.invest_row_sync_retire_tombstone()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  delete from public.invest_sync_tombstones
   where user_id = new.user_id
     and coll = tg_table_name
     and row_id = new.id::text;
  return new;
end;
$$;

create or replace function public.invest_row_sync_write_tombstone()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.invest_sync_tombstones (user_id, coll, row_id, deleted_at)
  values (old.user_id, tg_table_name, old.id::text, now())
  on conflict (user_id, coll, row_id) do update set deleted_at = now();
  return old;
end;
$$;

drop trigger if exists invest_watchlist_retire_tombstone on public.invest_watchlist;
create trigger invest_watchlist_retire_tombstone
  before insert on public.invest_watchlist
  for each row execute function public.invest_row_sync_admit_insert();
drop trigger if exists invest_watchlist_write_retire_tombstone on public.invest_watchlist;
create trigger invest_watchlist_write_retire_tombstone
  after insert or update on public.invest_watchlist
  for each row execute function public.invest_row_sync_retire_tombstone();
drop trigger if exists invest_watchlist_admit_delete on public.invest_watchlist;
create trigger invest_watchlist_admit_delete
  before delete on public.invest_watchlist
  for each row execute function public.invest_row_sync_admit_delete();
drop trigger if exists invest_watchlist_write_tombstone on public.invest_watchlist;
create trigger invest_watchlist_write_tombstone
  after delete on public.invest_watchlist
  for each row execute function public.invest_row_sync_write_tombstone();

drop trigger if exists invest_recurring_retire_tombstone on public.invest_recurring_contributions;
create trigger invest_recurring_retire_tombstone
  before insert on public.invest_recurring_contributions
  for each row execute function public.invest_row_sync_admit_insert();
drop trigger if exists invest_recurring_write_retire_tombstone on public.invest_recurring_contributions;
create trigger invest_recurring_write_retire_tombstone
  after insert or update on public.invest_recurring_contributions
  for each row execute function public.invest_row_sync_retire_tombstone();
drop trigger if exists invest_recurring_admit_delete on public.invest_recurring_contributions;
create trigger invest_recurring_admit_delete
  before delete on public.invest_recurring_contributions
  for each row execute function public.invest_row_sync_admit_delete();
drop trigger if exists invest_recurring_write_tombstone on public.invest_recurring_contributions;
create trigger invest_recurring_write_tombstone
  after delete on public.invest_recurring_contributions
  for each row execute function public.invest_row_sync_write_tombstone();

drop trigger if exists invest_scenarios_retire_tombstone on public.invest_stress_scenarios;
create trigger invest_scenarios_retire_tombstone
  before insert on public.invest_stress_scenarios
  for each row execute function public.invest_row_sync_admit_insert();
drop trigger if exists invest_scenarios_write_retire_tombstone on public.invest_stress_scenarios;
create trigger invest_scenarios_write_retire_tombstone
  after insert or update on public.invest_stress_scenarios
  for each row execute function public.invest_row_sync_retire_tombstone();
drop trigger if exists invest_scenarios_admit_delete on public.invest_stress_scenarios;
create trigger invest_scenarios_admit_delete
  before delete on public.invest_stress_scenarios
  for each row execute function public.invest_row_sync_admit_delete();
drop trigger if exists invest_scenarios_write_tombstone on public.invest_stress_scenarios;
create trigger invest_scenarios_write_tombstone
  after delete on public.invest_stress_scenarios
  for each row execute function public.invest_row_sync_write_tombstone();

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
  v_receipt_fingerprint text;
  v_receipt_coll text;
  v_receipt_row uuid;
  v_request_fingerprint text;
  v_revision bigint;
  v_result jsonb;
  v_deleted int;
begin
  v_user := auth.uid();
  if v_user is null or not public.invest_has_access() then
    raise exception 'access_denied' using errcode = '42501';
  end if;
  if p_operation_id is null or p_row_id is null
     or p_table not in ('invest_watchlist', 'invest_recurring_contributions', 'invest_stress_scenarios')
     or p_op not in ('upsert', 'delete') then
    raise exception 'bad_sync_write' using errcode = '22023';
  end if;

  -- Serialize retries of the same operation for this member, then return the
  -- durable receipt only when every mutation fact is the one first admitted.
  perform pg_advisory_xact_lock(hashtext(v_user::text || ':' || p_operation_id::text));
  v_request_fingerprint := pg_catalog.encode(extensions.digest(
    jsonb_build_object(
      'table', p_table,
      'row_id', p_row_id,
      'op', p_op,
      'body', coalesce(p_body, 'null'::jsonb)
    )::text,
    'sha256'
  ), 'hex');
  select result, request_fingerprint, coll, row_id
    into v_existing, v_receipt_fingerprint, v_receipt_coll, v_receipt_row
    from public.invest_sync_operations
   where user_id = v_user and operation_id = p_operation_id;
  if found then
    if v_receipt_fingerprint is not null then
      if v_receipt_fingerprint is distinct from v_request_fingerprint then
        raise exception 'key_conflict';
      end if;
    elsif v_receipt_coll is distinct from p_table or v_receipt_row is distinct from p_row_id then
      raise exception 'key_conflict';
    end if;
    return v_existing;
  end if;

  -- Independent operations for one member row serialize here. Exact retry is
  -- already reconciled above, so this lock never turns a lost response into a
  -- new mutation. Without it, an upsert could retire a tombstone while an
  -- independent delete was still writing that same tombstone, leaving row and
  -- tombstone together: a state that matches neither serial admission order.
  perform pg_advisory_xact_lock(hashtext(v_user::text || ':member-row:' || p_table || ':' || p_row_id::text));

  if p_op = 'upsert' then
    -- The table write trigger retires a superseded tombstone only after the
    -- row mutation exists, keeping the pair atomic for RPC and direct writes.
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

    get diagnostics v_deleted = row_count;
    if v_deleted > 0 then
      -- The AFTER DELETE trigger wrote or refreshed the tombstone in the same
      -- transaction. Its server revision is this delete's admission revision.
      select sync_revision into v_revision
        from public.invest_sync_tombstones
       where user_id = v_user and coll = p_table and row_id = p_row_id::text;
    else
      -- Deleting a row not yet present still needs durable deletion evidence:
      -- without it a later create could not be ordered against this delete.
      insert into public.invest_sync_tombstones (user_id, coll, row_id, deleted_at)
      values (v_user, p_table, p_row_id::text, now())
      on conflict (user_id, coll, row_id) do update set deleted_at = now()
      returning sync_revision into v_revision;
    end if;
  end if;

  v_result := jsonb_build_object(
    'result', 'ok',
    'revision', v_revision,
    'table', p_table,
    'row_id', p_row_id
  );
  insert into public.invest_sync_operations (
    user_id, operation_id, coll, row_id, request_fingerprint, result
  ) values (v_user, p_operation_id, p_table, p_row_id, v_request_fingerprint, v_result);
  return v_result;
end;
$$;

revoke execute on function public.invest_row_sync_write(uuid, text, uuid, text, jsonb)
  from public, anon, authenticated;
grant execute on function public.invest_row_sync_write(uuid, text, uuid, text, jsonb)
  to authenticated;

comment on function public.invest_row_sync_write(uuid, text, uuid, text, jsonb) is
  'Atomic member-row admission with server ordering and exact durable operation receipts.';
