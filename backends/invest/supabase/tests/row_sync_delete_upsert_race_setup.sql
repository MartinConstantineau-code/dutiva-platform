-- row_sync_delete_upsert_race setup — a valid tombstone for a row whose
-- create has not reached the server, plus timing-only instrumentation. The
-- pause begins after the upsert has locked that tombstone for retirement.

insert into auth.users (id, email, email_confirmed_at) values
  ('68686868-6868-4868-8868-686868686868', 'row-race@test.dev', now())
on conflict (id) do nothing;

insert into public.invest_access (user_id, role, granted_by)
values ('68686868-6868-4868-8868-686868686868', 'client', 'test')
on conflict (user_id) do nothing;

insert into public.invest_watchlist (id, user_id, asset_class, symbol)
values (
  '7a7a7a7a-7a7a-47a7-8a7a-7a7a7a7a7a7a',
  '68686868-6868-4868-8868-686868686868',
  'etf',
  'VCE.TO'
)
on conflict (id) do nothing;

insert into public.invest_sync_tombstones (user_id, coll, row_id, deleted_at)
values (
  '68686868-6868-4868-8868-686868686868',
  'invest_watchlist',
  '78787878-7878-4878-8878-787878787878',
  now()
), (
  '68686868-6868-4868-8868-686868686868',
  'invest_watchlist',
  '79797979-7979-4979-8979-797979797979',
  now()
)
on conflict (user_id, coll, row_id) do nothing;

create or replace function public.test_invest_row_sync_tombstone_pause()
returns trigger
language plpgsql
as $$
begin
  if tg_op = 'DELETE'
     and old.coll = 'invest_watchlist'
     and old.row_id in (
       '78787878-7878-4878-8878-787878787878',
       '79797979-7979-4979-8979-797979797979'
     ) then
    perform pg_sleep(1.2);
    return old;
  end if;
  if tg_op = 'INSERT'
     and new.coll = 'invest_watchlist'
     and new.row_id = '7a7a7a7a-7a7a-47a7-8a7a-7a7a7a7a7a7a' then
    perform pg_sleep(1.2);
    return new;
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;

drop trigger if exists test_invest_row_sync_tombstone_pause on public.invest_sync_tombstones;
create trigger test_invest_row_sync_tombstone_pause
  before delete on public.invest_sync_tombstones
  for each row execute function public.test_invest_row_sync_tombstone_pause();
drop trigger if exists aaa_test_row_sync_tombstone_insert_pause on public.invest_sync_tombstones;
create trigger aaa_test_row_sync_tombstone_insert_pause
  before insert on public.invest_sync_tombstones
  for each row execute function public.test_invest_row_sync_tombstone_pause();

create table if not exists public.test_invest_row_sync_deleted_revisions (
  row_id text primary key,
  sync_revision bigint not null
);
delete from public.test_invest_row_sync_deleted_revisions;
create or replace function public.test_invest_row_sync_capture_revision()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if old.coll = 'invest_watchlist'
     and old.row_id = '7a7a7a7a-7a7a-47a7-8a7a-7a7a7a7a7a7a' then
    insert into public.test_invest_row_sync_deleted_revisions (row_id, sync_revision)
    values (old.row_id, old.sync_revision)
    on conflict (row_id) do update set sync_revision = excluded.sync_revision;
  end if;
  return old;
end;
$$;
drop trigger if exists test_invest_row_sync_capture_revision on public.invest_sync_tombstones;
create trigger test_invest_row_sync_capture_revision
  before delete on public.invest_sync_tombstones
  for each row execute function public.test_invest_row_sync_capture_revision();
