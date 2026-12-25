-- Exactly one serial-order outcome may survive: either the upsert is later
-- (row, no tombstone) or the delete is later (tombstone, no row). A row plus
-- its tombstone matches neither order.

do $$
declare
  row_count int;
  tomb_count int;
  receipt_count int;
  update_revision bigint;
  delete_revision bigint;
begin
  select count(*) into row_count from public.invest_watchlist
   where id = '78787878-7878-4878-8878-787878787878';
  select count(*) into tomb_count from public.invest_sync_tombstones
   where user_id = '68686868-6868-4868-8868-686868686868'
     and coll = 'invest_watchlist'
     and row_id = '78787878-7878-4878-8878-787878787878';
  select count(*) into receipt_count from public.invest_sync_operations
   where user_id = '68686868-6868-4868-8868-686868686868'
     and operation_id in (
       '88888888-0000-4000-8000-0000000000a1',
       '88888888-0000-4000-8000-0000000000d1'
     );
  select (result->>'revision')::bigint into update_revision
    from public.invest_sync_operations
   where user_id = '68686868-6868-4868-8868-686868686868'
     and operation_id = '88888888-0000-4000-8000-0000000000a1';
  select (result->>'revision')::bigint into delete_revision
    from public.invest_sync_operations
   where user_id = '68686868-6868-4868-8868-686868686868'
     and operation_id = '88888888-0000-4000-8000-0000000000d1';

  if receipt_count <> 2 then
    raise exception 'delete/upsert race expected two durable receipts, got %', receipt_count;
  end if;
  if row_count + tomb_count <> 1 then
    raise exception 'delete/upsert race left an impossible row/tombstone state: row=% tombstone=%', row_count, tomb_count;
  end if;
  if row_count = 1 and update_revision <= delete_revision then
    raise exception 'upsert won without the newer admission revision: % <= %', update_revision, delete_revision;
  end if;
  if tomb_count = 1 and delete_revision <= update_revision then
    raise exception 'delete won without the newer admission revision: % <= %', delete_revision, update_revision;
  end if;
end $$;

-- A legacy direct INSERT uses the same admission lock before speculative
-- insertion. Racing it with an RPC delete must still leave exactly one state
-- matching a serial order. If the insert is later, its row revision is newer
-- than the delete receipt. If the delete is later, the row is gone and the
-- tombstone carries that delete receipt's revision.
do $$
declare
  row_count int;
  tomb_count int;
  row_revision bigint;
  delete_revision bigint;
  tomb_revision bigint;
begin
  select count(*) into row_count from public.invest_watchlist
   where id = '79797979-7979-4979-8979-797979797979';
  select count(*) into tomb_count from public.invest_sync_tombstones
   where user_id = '68686868-6868-4868-8868-686868686868'
     and coll = 'invest_watchlist'
     and row_id = '79797979-7979-4979-8979-797979797979';
  select sync_revision into row_revision from public.invest_watchlist
   where id = '79797979-7979-4979-8979-797979797979';
  select (result->>'revision')::bigint into delete_revision
    from public.invest_sync_operations
   where user_id = '68686868-6868-4868-8868-686868686868'
     and operation_id = '88888888-0000-4000-8000-0000000000d2';
  select sync_revision into tomb_revision from public.invest_sync_tombstones
   where user_id = '68686868-6868-4868-8868-686868686868'
     and coll = 'invest_watchlist'
     and row_id = '79797979-7979-4979-8979-797979797979';

  if delete_revision is null then
    raise exception 'direct-insert/delete race wrote no delete receipt';
  end if;
  if row_count + tomb_count <> 1 then
    raise exception 'direct-insert/delete race left an impossible row/tombstone state: row=% tombstone=%', row_count, tomb_count;
  end if;
  if row_count = 1 and (row_revision is null or row_revision <= delete_revision) then
    raise exception 'direct insert won without the newer admission revision: % <= %', row_revision, delete_revision;
  end if;
  if tomb_count = 1 and tomb_revision is distinct from delete_revision then
    raise exception 'direct delete tombstone revision % does not match receipt %', tomb_revision, delete_revision;
  end if;
end $$;

-- A legacy merge-upsert can wait behind a concurrent legacy delete after its
-- BEFORE INSERT admission work has already run. The write-complete trigger
-- must retire the delete's tombstone again; otherwise row plus tombstone
-- survives even though the upsert is the later serial write.
do $$
declare
  row_count int;
  tomb_count int;
begin
  select count(*) into row_count from public.invest_watchlist
   where id = '7a7a7a7a-7a7a-47a7-8a7a-7a7a7a7a7a7a';
  select count(*) into tomb_count from public.invest_sync_tombstones
   where user_id = '68686868-6868-4868-8868-686868686868'
     and coll = 'invest_watchlist'
     and row_id = '7a7a7a7a-7a7a-47a7-8a7a-7a7a7a7a7a7a';
  if row_count <> 1 or tomb_count <> 0 then
    raise exception 'legacy merge-upsert/delete race left an impossible row/tombstone state: row=% tombstone=%', row_count, tomb_count;
  end if;
end $$;

-- The surviving upsert must also carry the later server revision. PostgreSQL
-- sequences are allocated inside transactions, so assigning the upsert stamp
-- before an ON CONFLICT wait can otherwise invert the server order.
do $$
declare
  row_revision bigint;
  deleted_revision bigint;
begin
  select sync_revision into row_revision from public.invest_watchlist
   where id = '7a7a7a7a-7a7a-47a7-8a7a-7a7a7a7a7a7a';
  select sync_revision into deleted_revision
    from public.test_invest_row_sync_deleted_revisions
   where row_id = '7a7a7a7a-7a7a-47a7-8a7a-7a7a7a7a7a7a';
  if row_revision is null or deleted_revision is null or row_revision < deleted_revision then
    raise exception 'legacy merge-upsert/delete race inverted server revisions: row=% tombstone=%', row_revision, deleted_revision;
  end if;
end $$;

drop trigger if exists test_invest_row_sync_tombstone_pause on public.invest_sync_tombstones;
drop trigger if exists aaa_test_row_sync_tombstone_insert_pause on public.invest_sync_tombstones;
drop trigger if exists test_invest_row_sync_capture_revision on public.invest_sync_tombstones;
drop function if exists public.test_invest_row_sync_capture_revision();
drop table if exists public.test_invest_row_sync_deleted_revisions;
drop function if exists public.test_invest_row_sync_tombstone_pause();

select 'row sync delete/upsert race passed' as result;
