-- community_rls — the community + notes RLS surface enumerated end to
-- end, run against the local Supabase (supabase db start), never a live
-- project:
--
--   psql $DB_URL -v ON_ERROR_STOP=1 -f supabase/tests/community_rls.test.sql
--
-- Three members (a1 author, a2 reader, a3 staff) plus a4 with no member
-- row. Each table named in the policies gets its own checks: held posts,
-- reports, blocks, note threads/messages/requests, space membership,
-- handles and the standing row that carries mute/suspension.
-- Assertion style: ok(condition, label) raises on failure so the file
-- exits nonzero at the first break; raises(sql, match) demands an
-- error whose message contains `match`. Everything runs inside one
-- transaction that rolls back — local state is untouched at the end.

set client_min_messages = warning;

create or replace function pg_temp.ok(cond boolean, label text)
returns void language plpgsql as $$
begin
  if not coalesce(cond, false) then
    raise exception 'FAIL: %', label;
  end if;
  raise notice 'ok: %', label;
end $$;

create or replace function pg_temp.raises(sql text, match text, label text)
returns void language plpgsql as $$
begin
  execute sql;
  raise exception 'FAIL (no error): %', label;
exception when others then
  if sqlerrm like ('FAIL%') then raise; end if;
  if sqlerrm not ilike '%' || match || '%' then
    raise exception 'FAIL (wrong error "%"): %', sqlerrm, label;
  end if;
  raise notice 'ok: %', label;
end $$;

begin;

-- ── fixtures (as the trusted session, before any role switch) ────────
insert into auth.users (id, raw_user_meta_data) values
  ('00000000-0000-4000-8000-0000000000a1', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb),
  ('00000000-0000-4000-8000-0000000000a2', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb),
  ('00000000-0000-4000-8000-0000000000a3', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb),
  ('00000000-0000-4000-8000-0000000000a4', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb);

update auth.users
   set raw_user_meta_data = '{"adult_declared":false,"other":true}'::jsonb
 where id = '00000000-0000-4000-8000-0000000000a1';
select pg_temp.ok(
  (select raw_user_meta_data ->> 'adult_declared' = 'true'
     and raw_user_meta_data ->> 'other' = 'true'
   from auth.users where id = '00000000-0000-4000-8000-0000000000a1'),
  'the adult declaration is immutable while ordinary metadata still changes');

-- the provisioning trigger already made member rows; only a3 is staff.
update public.portal_members set is_staff = true
 where user_id = '00000000-0000-4000-8000-0000000000a3';
-- a4 stays a signed-in non-member: no portal_members row at all.
delete from public.portal_members
 where user_id = '00000000-0000-4000-8000-0000000000a4';

insert into public.community_handles (user_id, handle) values
  ('00000000-0000-4000-8000-0000000000a1', 'alpha'),
  ('00000000-0000-4000-8000-0000000000a2', 'beta'),
  ('00000000-0000-4000-8000-0000000000a3', 'gamma');

insert into public.community_spaces (id, slug, kind, name_en, name_fr, is_public) values
  ('10000000-0000-4000-8000-0000000000a1', 'pub-space', 'open', 'Pub', 'Pub', true),
  ('10000000-0000-4000-8000-0000000000a2', 'priv-space', 'open', 'Priv', 'Priv', false);

insert into public.community_space_members (space_id, member_id) values
  ('10000000-0000-4000-8000-0000000000a2', '00000000-0000-4000-8000-0000000000a2');

insert into public.community_posts (id, space_id, author_id, handle_text, body, status) values
  ('20000000-0000-4000-8000-0000000000a1', '10000000-0000-4000-8000-0000000000a1',
   '00000000-0000-4000-8000-0000000000a1', 'alpha', 'held post', 'held'),
  ('20000000-0000-4000-8000-0000000000a2', '10000000-0000-4000-8000-0000000000a1',
   '00000000-0000-4000-8000-0000000000a1', 'alpha', 'published post', 'published'),
  ('20000000-0000-4000-8000-0000000000a3', '10000000-0000-4000-8000-0000000000a2',
   '00000000-0000-4000-8000-0000000000a2', 'beta', 'private-space post', 'published');

insert into public.community_note_threads (id, member_a, member_b, handle_a, handle_b) values
  ('30000000-0000-4000-8000-0000000000a1',
   '00000000-0000-4000-8000-0000000000a1',
   '00000000-0000-4000-8000-0000000000a2', 'alpha', 'beta');

insert into public.community_note_messages (id, thread_id, author_id, handle_text, body, status) values
  ('40000000-0000-4000-8000-0000000000a1', '30000000-0000-4000-8000-0000000000a1',
   '00000000-0000-4000-8000-0000000000a1', 'alpha', 'note one', 'published'),
  ('40000000-0000-4000-8000-0000000000a2', '30000000-0000-4000-8000-0000000000a1',
   '00000000-0000-4000-8000-0000000000a2', 'beta', 'note two held', 'held');

insert into public.community_note_requests (id, sender_id, recipient_id, sender_handle, body, content_hash, status) values
  ('50000000-0000-4000-8000-0000000000a1',
   '00000000-0000-4000-8000-0000000000a1',
   '00000000-0000-4000-8000-0000000000a2', 'alpha', 'will you note?', 'h1', 'held'),
  ('50000000-0000-4000-8000-0000000000a2',
   '00000000-0000-4000-8000-0000000000a3',
   '00000000-0000-4000-8000-0000000000a2', 'gamma', 'pending request', 'h2', 'pending');

insert into public.member_standing (user_id, muted_until) values
  ('00000000-0000-4000-8000-0000000000a2', now() + interval '1 day'),
  ('00000000-0000-4000-8000-0000000000a1', null);

-- ── a2, an ordinary member ───────────────────────────────────────────
set role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000a2';

-- posts: published in a public space yes, a held post no — not even
-- reported as existing.
select pg_temp.ok(
  (select count(*) = 1 from public.community_posts
    where space_id = '10000000-0000-4000-8000-0000000000a1'),
  'a2 sees only the published post in the public space');
select pg_temp.ok(
  (select count(*) = 1 from public.community_posts
    where id = '20000000-0000-4000-8000-0000000000a3'),
  'a2 sees the published post in the private space it joined');

-- reports: may be filed on a published post, never on a held one; the
-- filer reads own, nobody else''s.
insert into public.community_reports (post_id, reason)
values ('20000000-0000-4000-8000-0000000000a2', 'spam');
select pg_temp.ok(
  (select count(*) = 1 from public.community_reports),
  'a2 filed a report and reads own');
select pg_temp.raises(
  $$insert into public.community_reports (post_id, reason)
    values ('20000000-0000-4000-8000-0000000000a1', 'spam')$$,
  'row-level security', 'a2 cannot report the held post it cannot see');

-- note thread + messages: both parties see the thread; a held message
-- is invisible to everyone but its author (and staff).
select pg_temp.ok(
  (select count(*) = 1 from public.community_note_threads),
  'a2 sees the note thread it is in');
select pg_temp.ok(
  (select count(*) = 2 from public.community_note_messages),
  'a2 sees the published note plus its own held note');

-- note reports: only on a published message in a thread the reporter
-- is in.
insert into public.community_note_reports (message_id, reason)
values ('40000000-0000-4000-8000-0000000000a1', 'spam');
select pg_temp.raises(
  $$insert into public.community_note_reports (message_id, reason)
    values ('40000000-0000-4000-8000-0000000000a2', 'spam')$$,
  'row-level security', 'a2 cannot report a held message');

-- note requests: sender reads all its own; recipient reads only the
-- ones that cleared review (pending+).
select pg_temp.ok(
  (select count(*) = 1 from public.community_note_requests
    where status = 'pending'),
  'a2 recipient sees only the pending request, not the held one');

-- blocks: a2 makes the block after the post/report surface above, reads
-- it back, and can lift it. The same row also governs community posts now.
insert into public.community_note_blocks (blocker_id, blocked_id, blocked_handle) values
  ('00000000-0000-4000-8000-0000000000a2',
   '00000000-0000-4000-8000-0000000000a1', 'alpha');
select pg_temp.ok(
  (select count(*) = 1 from public.community_note_blocks),
  'a2 reads its own block row');
select pg_temp.ok(
  (select count(*) = 0 from public.community_posts
    where id = '20000000-0000-4000-8000-0000000000a2'),
  'the block also takes a1''s published post out of a2''s community reads');
select pg_temp.raises(
  $$insert into public.community_note_blocks (blocker_id, blocked_id)
    values ('00000000-0000-4000-8000-0000000000a1',
            '00000000-0000-4000-8000-0000000000a3')$$,
  'row-level security', 'a2 cannot file a block under someone else');

-- handles, standing: own rows only.
select pg_temp.ok(
  (select count(*) = 1 from public.community_handles),
  'a2 sees only its own handle');
select pg_temp.ok(
  (select count(*) = 1 from public.member_standing
    where muted_until is not null),
  'a2 reads its own standing row (the mute)');

-- space membership: join an active space for self, never for another.
insert into public.community_space_members (space_id, member_id) values
  ('10000000-0000-4000-8000-0000000000a1', '00000000-0000-4000-8000-0000000000a2');
select pg_temp.raises(
  $$insert into public.community_space_members (space_id, member_id)
    values ('10000000-0000-4000-8000-0000000000a1',
            '00000000-0000-4000-8000-0000000000a1')$$,
  'row-level security', 'a2 cannot add another member to a space');

-- ── a1, the author ───────────────────────────────────────────────────
reset role; reset request.jwt.claim.sub;
set role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000a1';

select pg_temp.ok(
  (select count(*) = 2 from public.community_posts
    where space_id = '10000000-0000-4000-8000-0000000000a1'),
  'a1 sees its held and published posts');
select pg_temp.ok(
  (select count(*) = 0 from public.community_posts
    where id = '20000000-0000-4000-8000-0000000000a3'),
  'a1 cannot see a published post in a private space it has not joined');
select pg_temp.ok(
  (select count(*) = 1 from public.community_note_messages),
  'a1 sees the published note but not the peer''s held one');
select pg_temp.ok(
  (select count(*) = 1 from public.community_note_requests
    where status = 'held'),
  'a1 sender reads its own held request');
select pg_temp.ok(
  (select count(*) = 0 from public.community_reports),
  'a1 does not see the report filed on its own post');
select pg_temp.ok(
  (select count(*) = 0 from public.community_note_reports),
  'a1 does not see the note report filed on its note');
select pg_temp.ok(
  (select count(*) = 0 from public.community_note_blocks),
  'a1 cannot see that a2 blocked it');
select pg_temp.ok(
  (select count(*) = 0 from public.member_standing
    where user_id = '00000000-0000-4000-8000-0000000000a2'),
  'a1 cannot see a2''s standing/mute row');
select pg_temp.ok(
  (select count(*) = 1 from public.community_handles),
  'a1 sees only its own handle');

-- ── a4, signed in but not a member ──────────────────────────────────
reset role; reset request.jwt.claim.sub;
set role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000a4';

select pg_temp.ok((select count(*) = 0 from public.community_spaces),
  'a4 non-member sees no spaces at all');
select pg_temp.ok((select count(*) = 0 from public.community_posts),
  'a4 non-member sees no posts, published or not');
select pg_temp.ok((select count(*) = 0 from public.community_note_threads),
  'a4 sees no note threads');
select pg_temp.raises(
  $$insert into public.community_reports (post_id, reason)
    values ('20000000-0000-4000-8000-0000000000a2', 'spam')$$,
  'row-level security', 'a4 cannot file a report');

-- ── a3, staff: the whole surface opens ───────────────────────────────
reset role; reset request.jwt.claim.sub;
set role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000a3';

select pg_temp.ok((select count(*) = 3 from public.community_posts),
  'staff sees every post incl. held');
select pg_temp.ok((select count(*) = 2 from public.community_note_requests),
  'staff sees held note requests');
select pg_temp.ok((select count(*) = 1 from public.community_reports),
  'staff sees filed reports');
select pg_temp.ok((select count(*) = 1 from public.community_note_reports),
  'staff sees note reports');
select pg_temp.ok((select count(*) = 1 from public.community_note_blocks),
  'staff sees block rows');
select pg_temp.ok((select count(*) = 3 from public.community_handles),
  'staff sees all handles');
select pg_temp.ok((select count(*) = 2 from public.member_standing),
  'staff sees standing rows');

rollback;
