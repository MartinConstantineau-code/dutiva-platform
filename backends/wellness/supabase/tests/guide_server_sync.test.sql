-- guide_server_sync — guide lines and section-consent switches admit once,
-- carry server ordering, and late retries cannot reopen archived lines or
-- reverse a later consent decision.

set client_min_messages = warning;

create or replace function pg_temp.ok(cond boolean, label text)
returns void language plpgsql as $$
begin
  if not coalesce(cond, false) then
    raise exception 'FAIL: %', label;
  end if;
  raise notice 'ok: %', label;
end $$;

create or replace function pg_temp.expect_error(sql text, expected text, label text)
returns void language plpgsql as $$
declare
  v_error text;
begin
  begin
    execute sql;
    v_error := 'missing';
  exception when others then
    v_error := sqlerrm;
  end;
  if v_error is distinct from expected then
    raise exception 'FAIL: % error was %', label, v_error;
  end if;
  raise notice 'ok: %', label;
end $$;

begin;

insert into auth.users (id, raw_user_meta_data) values
  ('00000000-0000-4000-8000-0000000000e1', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb),
  ('00000000-0000-4000-8000-0000000000e2', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb);

set local role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000e1';

select public.portal_guide_line_write(
  '10000000-0000-4000-8000-000000000061',
  '00000000-0000-4000-8000-0000000000b1',
  's1', 'note', 'Original words', null, 0, 'member',
  '2026-01-01T00:00:00Z', '2026-01-01T00:00:00Z', null,
  null, null, null, false
);
select pg_temp.ok(
  (select body = 'Original words' and sync_revision is not null and updated_at is not null
   from public.portal_guide_lines
    where id = '00000000-0000-4000-8000-0000000000b1'),
  'the first guide-line admission writes and server-stamps the row');

select public.portal_guide_line_write(
  '10000000-0000-4000-8000-000000000062',
  '00000000-0000-4000-8000-0000000000b1',
  's1', 'note', 'Original words', null, 0, 'member',
  '2026-01-01T00:00:00Z', '2026-01-01T00:00:00Z', '2026-01-02T00:00:00Z',
  null, null, null, false
);
select public.portal_guide_line_write(
  '10000000-0000-4000-8000-000000000061',
  '00000000-0000-4000-8000-0000000000b1',
  's1', 'note', 'Original words', null, 0, 'member',
  '2026-01-01T00:00:00Z', '2026-01-01T00:00:00Z', null,
  null, null, null, false
);
select pg_temp.ok(
  (select archived_at is not null and body = 'Original words'
   from public.portal_guide_lines
    where id = '00000000-0000-4000-8000-0000000000b1'),
  'a late exact guide-line retry does not reopen after archival');
select pg_temp.expect_error(
  $$select public.portal_guide_line_write(
      '10000000-0000-4000-8000-000000000061',
      '00000000-0000-4000-8000-0000000000b1',
      's1', 'note', 'Retry must not reopen', null, 4, 'member',
      '2026-01-01T00:00:00Z', '2026-01-01T00:00:00Z', null,
      null, null, null, false)$$,
  'key_conflict',
  'an altered guide-line retry is a key conflict');

select public.portal_guide_line_write(
  '10000000-0000-4000-8000-000000000068',
  '00000000-0000-4000-8000-0000000000b1',
  's1', 'note', 'Restored words', null, 0, 'member',
  '2026-01-03T00:00:00Z', '2026-01-01T00:00:00Z', null,
  null, null, null, false
);
select pg_temp.ok(
  (select archived_at is null and body = 'Restored words'
   from public.portal_guide_lines
    where id = '00000000-0000-4000-8000-0000000000b1'),
  'a new restore operation may bring back an archived guide line');
select public.portal_guide_line_write(
  '10000000-0000-4000-8000-000000000062',
  '00000000-0000-4000-8000-0000000000b1',
  's1', 'note', 'Original words', null, 0, 'member',
  '2026-01-01T00:00:00Z', '2026-01-01T00:00:00Z', '2026-01-02T00:00:00Z',
  null, null, null, false
);
select pg_temp.ok(
  (select archived_at is null and body = 'Restored words'
   from public.portal_guide_lines
    where id = '00000000-0000-4000-8000-0000000000b1'),
  'a late exact archive retry does not undo a genuine restore');

select pg_temp.expect_error(
  $$delete from public.portal_guide_lines
     where id = '00000000-0000-4000-8000-0000000000b1'$$,
  'guide_line_delete_denied',
  'a member cannot hard-delete a guide line');

select public.portal_guide_section_write(
  '10000000-0000-4000-8000-000000000063', 's1', '2026-01-01T00:00:00Z');
select public.portal_guide_section_write(
  '10000000-0000-4000-8000-000000000064', 's1', null);
select public.portal_guide_section_write(
  '10000000-0000-4000-8000-000000000063', 's1', '2026-01-01T00:00:00Z');
select pg_temp.ok(
  (select mira_shared_at is null and sync_revision is not null
   from public.portal_guide_sections
    where user_id = '00000000-0000-4000-8000-0000000000e1' and section = 's1'),
  'a late exact section-share retry does not reverse revocation');
select pg_temp.expect_error(
  $$select public.portal_guide_section_write(
      '10000000-0000-4000-8000-000000000063', 's1', null)$$,
  'key_conflict',
  'an altered section-share retry is a key conflict');

select pg_temp.expect_error(
  $$select public.portal_guide_section_write(
      '10000000-0000-4000-8000-000000000065', 's6', now())$$,
  'invalid_guide_section',
  'the hard-day section cannot be shared');

select pg_temp.expect_error(
  $$select public.portal_guide_line_write(
      '10000000-0000-4000-8000-000000000066',
      '00000000-0000-4000-8000-0000000000b2',
      's2', 'move', 'Wrong kind', null, 0, 'member',
      now(), now(), null, null, null, null, false)$$,
  'invalid_guide',
  'a line kind outside its section is rejected');

insert into public.portal_guide_lines
  (id, user_id, section, kind, body, source)
values
  ('00000000-0000-4000-8000-0000000000b3',
   '00000000-0000-4000-8000-0000000000e1',
   's5', 'sign', 'A private sign', 'member');

set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000e2';
select pg_temp.expect_error(
  $$select public.portal_guide_line_write(
      '10000000-0000-4000-8000-000000000069',
      '00000000-0000-4000-8000-0000000000b4',
      's5', 'move', 'Cross-tenant pair', null, 0, 'member',
      now(), now(), null, null, null,
      '00000000-0000-4000-8000-0000000000b3', false)$$,
  'invalid_guide',
  'a guide pair cannot reference another member''s line');

select pg_temp.expect_error(
  $$select public.portal_guide_line_write(
      '10000000-0000-4000-8000-000000000067',
      '00000000-0000-4000-8000-0000000000b1',
      's1', 'note', 'Cross tenant', null, 0, 'member',
      now(), now(), null, null, null, null, false)$$,
  'foreign_row',
  'another member cannot claim an existing guide-line id');

set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000e1';
select pg_temp.ok(
  (select count(*) = 5 from public.portal_member_sync_operations
    where user_id in ('00000000-0000-4000-8000-0000000000e1',
                      '00000000-0000-4000-8000-0000000000e2')),
  'successful admissions and unchanged retry receipts are durable');

rollback;
