-- holds_saves — Held, the one gesture, and the private Saved shelf
-- (ADR-0009): quiet holds, the author-only count, and a shelf nobody
-- else reads. Same harness as social_feed.test.sql.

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

insert into auth.users (id, raw_user_meta_data) values
  ('00000000-0000-4000-8000-0000000000c1', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb),
  ('00000000-0000-4000-8000-0000000000c2', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb),
  ('00000000-0000-4000-8000-0000000000c3', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb);

delete from public.portal_members
 where user_id = '00000000-0000-4000-8000-0000000000c3';

insert into public.community_handles (user_id, handle) values
  ('00000000-0000-4000-8000-0000000000c1', 'river'),
  ('00000000-0000-4000-8000-0000000000c2', 'stone');
-- c3 has no handle.

insert into public.community_spaces (id, slug, kind, name_en, name_fr, is_public) values
  ('11000000-0000-4000-8000-0000000000c1', 'hs-pub', 'open', 'Pub', 'Pub', true);

insert into public.community_posts (id, space_id, author_id, handle_text, body, status, published_at) values
  ('21000000-0000-4000-8000-0000000000c1', '11000000-0000-4000-8000-0000000000c1',
   '00000000-0000-4000-8000-0000000000c1', 'river', 'river post', 'published', now());

-- c1 blocked c3 (superuser insert — the row exists regardless of who
-- writes it; what matters is the pair).
insert into public.community_note_blocks (blocker_id, blocked_id) values
  ('00000000-0000-4000-8000-0000000000c1', '00000000-0000-4000-8000-0000000000c3');

-- ── holds, as c2 ─────────────────────────────────────────────────────
set role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000c2';

insert into public.community_holds (post_id) values
  ('21000000-0000-4000-8000-0000000000c1');
select pg_temp.ok(
  (select count(*) = 1 from public.community_holds
    where member_id = auth.uid()),
  'a hold names only the post; the caller owns the row');
delete from public.community_holds where post_id = '21000000-0000-4000-8000-0000000000c1';

insert into public.community_saves (post_id) values
  ('21000000-0000-4000-8000-0000000000c1');
select pg_temp.ok(
  (select count(*) = 1 from public.community_saves
    where member_id = auth.uid()),
  'a save names only the post; the caller owns the row');
delete from public.community_saves where post_id = '21000000-0000-4000-8000-0000000000c1';

insert into public.community_holds (post_id, member_id) values
  ('21000000-0000-4000-8000-0000000000c1', '00000000-0000-4000-8000-0000000000c2');
select pg_temp.ok(
  (select count(*) = 1 from public.community_holds),
  'c2 holds the post and reads the own row');

select pg_temp.raises(
  $$insert into public.community_holds (post_id, member_id) values
    ('21000000-0000-4000-8000-0000000000c1', '00000000-0000-4000-8000-0000000000c2')$$,
  'duplicate', 'one hold per member per post');

select pg_temp.ok(
  public.community_hold_count('21000000-0000-4000-8000-0000000000c1') is null,
  'the count is null for anyone but the author');

-- saves are private: c2 saves, c1 reads nothing of it.
insert into public.community_saves (post_id, member_id) values
  ('21000000-0000-4000-8000-0000000000c1', '00000000-0000-4000-8000-0000000000c2');

reset role; reset request.jwt.claim.sub;
set role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000c1';

select pg_temp.ok(
  (select count(*) = 0 from public.community_holds),
  'holds are quiet: the author reads no rows');
select pg_temp.ok(
  public.community_hold_count('21000000-0000-4000-8000-0000000000c1') = 1,
  'the author alone gets the count');
select pg_temp.ok(
  (select count(*) = 0 from public.community_saves),
  'the shelf is private: the author reads nothing of it');

-- unholding is a delete, as c2 again.
reset role; reset request.jwt.claim.sub;
set role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000c2';
delete from public.community_holds where post_id = '21000000-0000-4000-8000-0000000000c1';
select pg_temp.ok(
  (select count(*) = 0 from public.community_holds),
  'unholding deletes the row');

-- no handle, no holding.
reset role; reset request.jwt.claim.sub;
set role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000c3';
select pg_temp.raises(
  $$insert into public.community_holds (post_id, member_id) values
    ('21000000-0000-4000-8000-0000000000c1', '00000000-0000-4000-8000-0000000000c3')$$,
  'row-level security', 'a member without an active handle cannot hold');

-- a block in either direction refuses the hold.
select pg_temp.raises(
  $$insert into public.community_holds (post_id, member_id) values
    ('21000000-0000-4000-8000-0000000000c1', '00000000-0000-4000-8000-0000000000c3')$$,
  'row-level security', 'a blocked member cannot hold the blocker''s post');

reset role; reset request.jwt.claim.sub;
set role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000c2';
insert into public.community_note_blocks (blocked_id) values
  ('00000000-0000-4000-8000-0000000000c1');
select pg_temp.ok(
  (select count(*) = 1 from public.community_note_blocks
    where blocker_id = auth.uid() and blocked_id = '00000000-0000-4000-8000-0000000000c1'),
  'a note block names only the blocked member; the caller owns the row');

rollback;
