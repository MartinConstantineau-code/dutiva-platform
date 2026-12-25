-- journal_server_sync — journal admission is idempotent, server-stamped and
-- delete-final; account erasure removes the sync metadata it creates.

set client_min_messages = warning;

create or replace function pg_temp.ok(cond boolean, label text)
returns void language plpgsql as $$
begin
  if not coalesce(cond, false) then
    raise exception 'FAIL: %', label;
  end if;
  raise notice 'ok: %', label;
end $$;

begin;

insert into auth.users (id, raw_user_meta_data) values
  ('00000000-0000-4000-8000-0000000000d1', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb),
  ('00000000-0000-4000-8000-0000000000d2', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb);

set local role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000d1';

select public.portal_journal_sync_write(
  '10000000-0000-4000-8000-000000000001',
  '00000000-0000-4000-8000-0000000000e1',
  'Before the network dropped.',
  null,
  '2001-01-01T00:00:00Z',
  '2000-12-31',
  false
) as first_result;

select pg_temp.ok(
  (select body = 'Before the network dropped.'
     and sync_revision is not null
     and updated_at > created_at
   from public.portal_journal_entries
    where id = '00000000-0000-4000-8000-0000000000e1'),
  'the first admission writes the row and server-stamps it');

-- The exact same operation retried after a lost response is receipt replay.
select public.portal_journal_sync_write(
  '10000000-0000-4000-8000-000000000001',
  '00000000-0000-4000-8000-0000000000e1',
  'Before the network dropped.',
  null,
  '2001-01-01T00:00:00Z',
  '2000-12-31',
  false
) as retry_result;

select pg_temp.ok(
  (select body = 'Before the network dropped.' from public.portal_journal_entries
    where id = '00000000-0000-4000-8000-0000000000e1'),
  'a retried operation does not write a second time');
select pg_temp.ok(
  (select count(*) = 1 from public.portal_member_sync_operations
    where user_id = '00000000-0000-4000-8000-0000000000d1'
      and operation_id = '10000000-0000-4000-8000-000000000001'
      and coll = 'portal_journal_entries'),
  'the admission has one durable receipt');

-- Reusing that operation identity for different mutation facts is not the
-- same operation. It must fail closed rather than replay false evidence.
do $$
declare
  v_error text;
begin
  begin
    perform public.portal_journal_sync_write(
      '10000000-0000-4000-8000-000000000001',
      '00000000-0000-4000-8000-0000000000e1',
      'A mistaken retry must not apply.',
      null,
      '2001-01-01T00:00:00Z',
      '2000-12-31',
      false
    );
    v_error := 'missing';
  exception when others then
    v_error := sqlerrm;
  end;
  if v_error is distinct from 'key_conflict' then
    raise exception 'FAIL: altered retry error was %', v_error;
  end if;
end $$;
select pg_temp.ok(
  (select body = 'Before the network dropped.' from public.portal_journal_entries
    where id = '00000000-0000-4000-8000-0000000000e1'),
  'an altered retry is a key conflict');

-- Another admission deletes the page.
select public.portal_journal_sync_write(
  '10000000-0000-4000-8000-000000000002',
  '00000000-0000-4000-8000-0000000000e1',
  'Before the network dropped.',
  null,
  '2001-01-01T00:00:00Z',
  '2000-12-31',
  true
) as delete_result;

select pg_temp.ok(
  (select count(*) = 0 from public.portal_journal_entries
    where id = '00000000-0000-4000-8000-0000000000e1'),
  'the delete admission removes the row');
select pg_temp.ok(
  (select count(*) = 1 from public.portal_sync_tombstones
    where user_id = '00000000-0000-4000-8000-0000000000d1'
      and coll = 'portal_journal_entries'
      and row_id = '00000000-0000-4000-8000-0000000000e1'),
  'the delete admission writes a tombstone');

select public.portal_journal_sync_write(
  '10000000-0000-4000-8000-000000000002',
  '00000000-0000-4000-8000-0000000000e1',
  'Before the network dropped.',
  null,
  '2001-01-01T00:00:00Z',
  '2000-12-31',
  true
) as exact_delete_retry_result;
do $$
declare
  v_error text;
begin
  begin
    perform public.portal_journal_sync_write(
      '10000000-0000-4000-8000-000000000002',
      '00000000-0000-4000-8000-0000000000e1',
      'Before the network dropped.',
      null,
      '2001-01-01T00:00:00Z',
      '2000-12-31',
      false
    );
    v_error := 'missing';
  exception when others then
    v_error := sqlerrm;
  end;
  if v_error is distinct from 'key_conflict' then
    raise exception 'FAIL: altered delete retry error was %', v_error;
  end if;
end $$;
select pg_temp.ok(
  (select count(*) = 1 from public.portal_member_sync_operations
    where user_id = '00000000-0000-4000-8000-0000000000d1'
      and operation_id = '10000000-0000-4000-8000-000000000002'),
  'an exact delete retry replays and altered facts conflict');

-- The original operation arriving late now replays its receipt only: it does
-- not resurrect the deleted page.
select public.portal_journal_sync_write(
  '10000000-0000-4000-8000-000000000001',
  '00000000-0000-4000-8000-0000000000e1',
  'Before the network dropped.',
  null,
  '2001-01-01T00:00:00Z',
  '2000-12-31',
  false
) as late_retry_result;

select pg_temp.ok(
  (select count(*) = 0 from public.portal_journal_entries
    where id = '00000000-0000-4000-8000-0000000000e1'),
  'a late retry after delete does not resurrect the page');

-- A genuinely new edit admitted after the delete is refused as delete-final.
do $$
declare
  v_error text;
begin
  begin
    perform public.portal_journal_sync_write(
      '10000000-0000-4000-8000-000000000003',
      '00000000-0000-4000-8000-0000000000e1',
      'A later edit.',
      null,
      '2001-01-01T00:00:00Z',
      '2000-12-31',
      false
    );
    v_error := 'missing';
  exception when others then
    v_error := sqlerrm;
  end;
  if v_error is distinct from 'journal_entry_deleted' then
    raise exception 'FAIL: later upsert error was %', v_error;
  end if;
end $$;
select pg_temp.ok(true, 'a later upsert is delete-final');

-- Receipts written before exact fingerprinting do not contain enough facts
-- to reject an altered retry. During cutover they remain replayable only for
-- the same collection and row; reuse for another row still fails closed.
select public.portal_journal_sync_write(
  '10000000-0000-4000-8000-000000000005',
  '00000000-0000-4000-8000-0000000000e4',
  'A pre-fingerprint receipt row.',
  null,
  '2001-01-01T00:00:00Z',
  null,
  false
);
reset role;
update public.portal_member_sync_operations
   set request_fingerprint = null
 where user_id = '00000000-0000-4000-8000-0000000000d1'
   and operation_id = '10000000-0000-4000-8000-000000000005';
set local role authenticated;
select public.portal_journal_sync_write(
  '10000000-0000-4000-8000-000000000005',
  '00000000-0000-4000-8000-0000000000e4',
  'Legacy altered facts still replay during cutover.',
  null,
  '2001-01-01T00:00:00Z',
  null,
  false
);
select pg_temp.ok(
  (select body = 'A pre-fingerprint receipt row.'
   from public.portal_journal_entries
    where id = '00000000-0000-4000-8000-0000000000e4'),
  'a legacy receipt remains replayable for the same row');
do $$
declare
  v_error text;
begin
  begin
    perform public.portal_journal_sync_write(
      '10000000-0000-4000-8000-000000000005',
      '00000000-0000-4000-8000-0000000000e5',
      'A legacy id cannot move rows.',
      null,
      '2001-01-01T00:00:00Z',
      null,
      false
    );
    v_error := 'missing';
  exception when others then
    v_error := sqlerrm;
  end;
  if v_error is distinct from 'key_conflict' then
    raise exception 'FAIL: legacy row reuse error was %', v_error;
  end if;
end $$;
select pg_temp.ok(true, 'a legacy receipt cannot move to another row');

-- Legacy direct writes are server-stamped too, and their deletes create the
-- same tombstone barrier during the client cutover.
insert into public.portal_journal_entries
  (id, user_id, body, created_at, updated_at) values
  ('00000000-0000-4000-8000-0000000000e2',
   '00000000-0000-4000-8000-0000000000d1',
   'A legacy direct write.',
   '2001-01-01T00:00:00Z', '2999-01-01T00:00:00Z');
select pg_temp.ok(
  (select updated_at < '2999-01-01T00:00:00Z'::timestamptz
     and sync_revision is not null
   from public.portal_journal_entries
    where id = '00000000-0000-4000-8000-0000000000e2'),
  'a direct write cannot supply update authority');
delete from public.portal_journal_entries
 where id = '00000000-0000-4000-8000-0000000000e2';
select pg_temp.ok(
  (select count(*) = 1 from public.portal_sync_tombstones
    where user_id = '00000000-0000-4000-8000-0000000000d1'
      and coll = 'portal_journal_entries'
      and row_id = '00000000-0000-4000-8000-0000000000e2'),
  'a direct delete writes the tombstone');

-- A live row owned by one member cannot be overwritten through a collision.
insert into public.portal_journal_entries
  (id, user_id, body, created_at, updated_at) values
  ('00000000-0000-4000-8000-0000000000e3',
   '00000000-0000-4000-8000-0000000000d1',
   'Still mine.',
   '2001-01-01T00:00:00Z', '2001-01-01T00:00:00Z');

-- A cross-tenant id collision is refused, not overwritten.
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000d2';
do $$
declare
  v_error text;
begin
  begin
    perform public.portal_journal_sync_write(
      '10000000-0000-4000-8000-000000000004',
      '00000000-0000-4000-8000-0000000000e3',
      'Not mine.',
      null,
      now(),
      null,
      false
    );
    v_error := 'missing';
  exception when others then
    v_error := sqlerrm;
  end;
  -- The first user's tombstone makes this delete-final before ownership is
  -- even considered; either refusal proves there is no cross-tenant write.
  if v_error is distinct from 'access_denied' then
    raise exception 'FAIL: cross-tenant collision error was %', v_error;
  end if;
end $$;
select pg_temp.ok(true, 'a cross-tenant id collision is refused');

-- Erasure removes rows, tombstones and sync receipts rather than retaining
-- sync metadata after the account is gone.
reset role;
select public.erase_member(
  '00000000-0000-4000-8000-0000000000d1',
  '10000000-0000-4000-8000-0000000000e5'
);
select pg_temp.ok(
  (select count(*) = 0 from public.portal_member_sync_operations
    where user_id = '00000000-0000-4000-8000-0000000000d1'),
  'erasure removes journal operation receipts');
select pg_temp.ok(
  (select count(*) = 0 from public.portal_sync_tombstones
    where user_id = '00000000-0000-4000-8000-0000000000d1'),
  'erasure removes journal tombstones');
select pg_temp.ok(
  (select count(*) = 0 from auth.users
    where id = '00000000-0000-4000-8000-0000000000d1'),
  'erasure still deletes the auth identity atomically');

rollback;
