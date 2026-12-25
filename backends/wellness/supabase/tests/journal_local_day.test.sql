-- journal_local_day — the server keeps the member-local day captured when
-- a journal entry is written, nullable only for rows older than the contract.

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

insert into public.portal_journal_entries
  (id, user_id, body, created_at, updated_at, local_day) values
  ('00000000-0000-4000-8000-0000000000e1',
   '00000000-0000-4000-8000-0000000000d1',
   'Written just before midnight at home.',
   '2026-11-11T02:30:00Z', '2026-11-11T02:30:00Z', '2026-11-10');

insert into public.portal_journal_entries
  (id, user_id, body, created_at, updated_at, local_day) values
  ('00000000-0000-4000-8000-0000000000e2',
   '00000000-0000-4000-8000-0000000000d1',
   'A row written before the contract.',
   '2025-01-01T00:30:00Z', '2025-01-01T00:30:00Z', null);

select pg_temp.ok(
  (select local_day = '2026-11-10'::date from public.portal_journal_entries
    where id = '00000000-0000-4000-8000-0000000000e1'),
  'the captured member-local day round-trips as a date');
select pg_temp.ok(
  (select local_day is null from public.portal_journal_entries
    where id = '00000000-0000-4000-8000-0000000000e2'),
  'legacy rows may keep a null day rather than inventing one');

set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000d2';
select pg_temp.ok(
  (select count(*) = 0 from public.portal_journal_entries
    where id in ('00000000-0000-4000-8000-0000000000e1',
                 '00000000-0000-4000-8000-0000000000e2')),
  'another member cannot read the day or the entry');

rollback;
