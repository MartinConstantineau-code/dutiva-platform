-- Durable operation receipts for account-erasure retries. A response lost
-- after the atomic commit is reconciled by the client-supplied operation id;
-- the row changes to account_deleted in the same transaction as auth deletion,
-- never afterwards, so post-commit state cannot be mistaken for a pre-commit
-- failure.
begin;

drop function if exists public.invest_erase_account(uuid, text);

create table if not exists public.invest_erasure_operations (
  operation_id uuid primary key,
  erased_user_id uuid not null,
  status text not null check (status in ('account_deleted', 'complete')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.invest_erasure_operations enable row level security;
revoke all on public.invest_erasure_operations from public, anon, authenticated;
grant select, insert, update, delete on public.invest_erasure_operations to service_role;

comment on table public.invest_erasure_operations is
  'Bearer-operation receipts for reconciling Invest account-erasure retries after lost responses; service-role only.';

create or replace function public.invest_erase_account(p_user uuid, p_email text default null, p_operation_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  -- Deletion order matters where rows reference one another. The lock order
  -- below is alphabetical; this order is children before parents, as the
  -- edge function previously spelled it.
  v_delete_order text[] := array[
    'invest_call_scores',
    'invest_calls',
    'invest_idea_themes',
    'invest_chat_attachments',
    'invest_chat_messages',
    'invest_chat_threads',
    'invest_order_fills',
    'invest_orders',
    'invest_signals',
    'agent_suggestions',
    'invest_positions',
    'invest_cash_events',
    'invest_recurring_contributions',
    'invest_check_answers',
    'invest_theses',
    'invest_thesis_events',
    'invest_goals',
    'invest_decisions',
    'invest_charters',
    'invest_scan_items',
    'invest_watchlist',
    'invest_news_source_mutes',
    'invest_memories',
    'invest_memory_consent_receipts',
    'invest_memory_consent_epoch',
    'invest_memory_items',
    'invest_book_snapshots',
    'invest_market_snapshots',
    'invest_stress_scenarios',
    'invest_sync_tombstones',
    'invest_sync_operations',
    'invest_user_profile',
    'ai_telemetry_events',
    'ai_usage_claims',
    'invest_strategies',
    'invest_accounts',
    'invest_bot_runs',
    'profiles',
    'invest_access'
  ];
  v_table text;
  v_missing text[];
  v_remaining bigint;
  v_email text := lower(nullif(btrim(coalesce(p_email, '')), ''));
  v_storage_prefix text;
begin
  if p_user is null then
    return jsonb_build_object('error', 'not_signed_in');
  end if;

  -- Charter receipts are introduced by later migrations. Include them when
  -- those migrations have landed without making this earlier migration depend
  -- on tables that do not exist yet at its own point in the series.
  if to_regclass('public.invest_charter_draft_operations') is not null then
    v_delete_order := array_append(v_delete_order, 'invest_charter_draft_operations');
  end if;
  if to_regclass('public.invest_charter_lifecycle_operations') is not null then
    v_delete_order := array_append(v_delete_order, 'invest_charter_lifecycle_operations');
  end if;

  -- Serialize with any concurrent erase attempt for this account. Personal
  -- table locks below serialize with concurrent writers.
  perform id from auth.users where id = p_user for update;
  if not found then
    return jsonb_build_object('error', 'not_found');
  end if;

  foreach v_table in array v_delete_order loop
    if to_regclass(format('public.%I', v_table)) is null then
      raise exception 'erasure_schema_missing:%', v_table;
    end if;
  end loop;

  -- Schema drift must fail loudly, never erase most of a new member-owned
  -- table because this function was not updated. invest_erasure_cleanups
  -- deliberately uses erased_user_id rather than user_id.
  select array_agg(c.relname order by c.relname) into v_missing
    from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    join pg_attribute a on a.attrelid = c.oid
   where n.nspname = 'public'
     and c.relkind in ('r', 'p')
     and a.attname = 'user_id'
     and a.attnum > 0
     and not a.attisdropped
     and c.relname <> all (v_delete_order);
  if v_missing is not null then
    raise exception 'erasure_schema_gap:%', array_to_string(v_missing, ',');
  end if;

  -- Lock in one deterministic order. EXCLUSIVE blocks the ROW EXCLUSIVE
  -- locks taken by inserts/updates/deletes while leaving unrelated reads
  -- alone. Rows committed before the lock are inside the purge; rows after
  -- it cannot appear because the auth user is deleted in this transaction.
  for v_table in
    select c.relname
      from pg_class c
      join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'public'
       and c.relkind in ('r', 'p')
       and c.relname = any (v_delete_order)
     order by c.relname
  loop
    execute format('lock table public.%I in exclusive mode', v_table);
  end loop;
  lock table public.invest_invite_requests in exclusive mode;

  v_storage_prefix := format('chat/%s', p_user);
  insert into public.invest_erasure_cleanups (erased_user_id, storage_prefix)
  values (p_user, v_storage_prefix)
  on conflict (erased_user_id) do update set
    storage_prefix = excluded.storage_prefix,
    attempts = 0,
    last_error = null,
    updated_at = now();

  foreach v_table in array v_delete_order loop
    execute format('delete from public.%I where user_id = $1', v_table)
      using p_user;
  end loop;
  if v_email is not null then
    delete from public.invest_invite_requests where lower(email) = v_email;
  end if;

  if p_operation_id is not null then
    -- No update here: a receipt never changes the person it names.
    -- A conflicting id is an error and rolls the whole erasure back.
    insert into public.invest_erasure_operations (operation_id, erased_user_id, status)
    values (p_operation_id, p_user, 'account_deleted');
  end if;

  delete from auth.users where id = p_user;
  if not found then
    raise exception 'erasure_auth_user_missing';
  end if;

  -- Trigger/cascade mistakes and rows resurrected by server logic must fail
  -- the whole transaction rather than leave an orphaned member row behind.
  foreach v_table in array v_delete_order loop
    execute format('select count(*) from public.%I where user_id = $1', v_table)
      into v_remaining
      using p_user;
    if v_remaining <> 0 then
      raise exception 'erasure_incomplete:%', v_table;
    end if;
  end loop;

  return jsonb_build_object('ok', true, 'storage_prefix', v_storage_prefix);
end;
$$;

revoke execute on function public.invest_erase_account(uuid, text, uuid)
  from public, anon, authenticated;
grant execute on function public.invest_erase_account(uuid, text, uuid) to service_role;

comment on function public.invest_erase_account(uuid, text, uuid) is
  'Atomic Invest erasure with an operation receipt: lock member tables, purge rows, delete the auth user and verify no member-keyed rows remain in one transaction.';

commit;
