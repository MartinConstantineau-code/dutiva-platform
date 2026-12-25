-- Atomic erasure regression: member rows, auth identity, manual market rows,
-- invite email intake, sync receipts and the durable storage-cleanup receipt.

insert into auth.users (id, email)
values ('7e170001-7e17-47e1-87e1-7e1700010001', 'erase@example.test');
insert into public.profiles (user_id)
values ('7e170001-7e17-47e1-87e1-7e1700010001');
insert into public.invest_access (user_id)
values ('7e170001-7e17-47e1-87e1-7e1700010001');
insert into public.invest_sync_operations (user_id, operation_id, coll, row_id, result)
values (
  '7e170001-7e17-47e1-87e1-7e1700010001',
  '7e170002-7e17-47e1-87e1-7e1700020001',
  'invest_watchlist',
  '7e170003-7e17-47e1-87e1-7e1700030001',
  '{"result":"ok"}'::jsonb
);
insert into public.invest_charter_draft_operations
  (user_id, operation_id, request, result)
values (
  '7e170001-7e17-47e1-87e1-7e1700010001',
  '7e170004-7e17-47e1-87e1-7e1700040001',
  '{"op":"upsert"}'::jsonb,
  '{"result":"ok"}'::jsonb
);
insert into public.invest_charter_lifecycle_operations
  (user_id, operation_id, action, request, result)
values (
  '7e170001-7e17-47e1-87e1-7e1700010001',
  '7e170005-7e17-47e1-87e1-7e1700050001',
  'confirm',
  '{"client":{"id":"7e170006-7e17-47e1-87e1-7e1700060001"},"commit":{}}'::jsonb,
  '{"ok":true}'::jsonb
);
insert into public.invest_market_snapshots (asset_class, symbol, user_id, price, as_of, source)
values
  ('equity', 'ERASEME', '7e170001-7e17-47e1-87e1-7e1700010001', 10, now(), 'manual'),
  ('equity', 'SHAREDKEEP', null, 10, now(), 'feed');
insert into public.invest_invite_requests (email)
values ('erase@example.test');

do $$
declare
  v_result jsonb;
begin
  select public.invest_erase_account(
    '7e170001-7e17-47e1-87e1-7e1700010001',
    'erase@example.test',
    '7e1700aa-7e17-47e1-87e1-7e1700aa0001'
  ) into v_result;

  if coalesce((v_result ->> 'ok')::boolean, false) is not true then
    raise exception 'erasure did not return ok: %', v_result;
  end if;
  if exists (
    select 1 from auth.users where id = '7e170001-7e17-47e1-87e1-7e1700010001'
  ) then
    raise exception 'auth user survived erasure';
  end if;
  if exists (
    select 1 from public.invest_sync_operations
    where user_id = '7e170001-7e17-47e1-87e1-7e1700010001'
  ) then
    raise exception 'sync operation receipt survived erasure';
  end if;
  if exists (
    select 1 from public.invest_charter_draft_operations
    where user_id = '7e170001-7e17-47e1-87e1-7e1700010001'
  ) then
    raise exception 'charter draft-sync receipt survived erasure';
  end if;
  if exists (
    select 1 from public.invest_charter_lifecycle_operations
    where user_id = '7e170001-7e17-47e1-87e1-7e1700010001'
  ) then
    raise exception 'charter lifecycle receipt survived erasure';
  end if;
  if exists (
    select 1 from public.profiles
    where user_id = '7e170001-7e17-47e1-87e1-7e1700010001'
  ) then
    raise exception 'profile survived erasure';
  end if;
  if exists (
    select 1 from public.invest_market_snapshots
    where source = 'manual' and symbol = 'ERASEME'
  ) then
    raise exception 'manual market row survived erasure';
  end if;
  if not exists (
    select 1 from public.invest_market_snapshots
    where source = 'feed' and symbol = 'SHAREDKEEP' and user_id is null
  ) then
    raise exception 'shared market feed row was over-erased';
  end if;
  if exists (
    select 1 from public.invest_invite_requests where email = 'erase@example.test'
  ) then
    raise exception 'invite email survived erasure';
  end if;
  if not exists (
    select 1 from public.invest_erasure_cleanups
    where erased_user_id = '7e170001-7e17-47e1-87e1-7e1700010001'
      and storage_prefix = 'chat/7e170001-7e17-47e1-87e1-7e1700010001'
      and sweep_until > now() + interval '47 hours'
  ) then
    raise exception 'durable storage cleanup receipt missing';
  end if;
  if not exists (
    select 1 from public.invest_erasure_operations
    where operation_id = '7e1700aa-7e17-47e1-87e1-7e1700aa0001'
      and erased_user_id = '7e170001-7e17-47e1-87e1-7e1700010001'
      and status = 'account_deleted'
  ) then
    raise exception 'atomic erasure operation receipt missing';
  end if;
end;
$$;

-- Schema drift fails closed. A new user_id-keyed member table that this
-- function does not know must refuse erasure rather than produce a partial
-- delete. The probe table is rolled back with the rest of this transaction.
begin;
create table public.erasure_gap_probe (user_id uuid);
insert into auth.users (id, email)
values ('7e170011-7e17-47e1-87e1-7e1700110001', 'gap@example.test');
do $$
begin
  begin
    perform public.invest_erase_account(
      '7e170011-7e17-47e1-87e1-7e1700110001',
      'gap@example.test'
    );
    raise exception 'schema gap was not refused';
  exception
    when others then
      if sqlerrm not like 'erasure_schema_gap:%' then
        raise;
      end if;
  end;
end;
$$;
rollback;
