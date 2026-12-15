-- Member-row operation receipts name one exact mutation. A retry with the
-- same operation id and facts replays the receipt; reusing that id for a
-- different mutation is `key_conflict`, never silent evidence of success.
--
-- Receipts written before this migration do not carry enough facts to make
-- that distinction. They remain replayable only for the same table and row;
-- new receipts carry the exact request fingerprint.

begin;

alter table public.invest_sync_operations
  add column if not exists request_fingerprint text;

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

commit;
