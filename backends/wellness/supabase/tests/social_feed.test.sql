-- social_feed — the ADR-0009 server surface: quiet follows, the shared
-- check-in row, the moderated about line, hard-topic posts and the
-- For you pool. Same harness as community_rls.test.sql: one transaction,
-- rolled back at the end; ok() raises at the first break.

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
  ('00000000-0000-4000-8000-0000000000b1', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb),
  ('00000000-0000-4000-8000-0000000000b2', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb),
  ('00000000-0000-4000-8000-0000000000b3', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb),
  ('00000000-0000-4000-8000-0000000000b4', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb);

delete from public.portal_members
 where user_id = '00000000-0000-4000-8000-0000000000b3';

insert into public.community_handles (user_id, handle) values
  ('00000000-0000-4000-8000-0000000000b1', 'river'),
  ('00000000-0000-4000-8000-0000000000b2', 'stone'),
  ('00000000-0000-4000-8000-0000000000b4', 'cloud');
-- b3 has no handle.

insert into public.community_spaces (id, slug, kind, name_en, name_fr, is_public) values
  ('11000000-0000-4000-8000-0000000000b1', 'sf-pub', 'open', 'Pub', 'Pub', true),
  ('11000000-0000-4000-8000-0000000000b2', 'sf-priv', 'open', 'Priv', 'Priv', false);

insert into public.community_posts (id, space_id, author_id, handle_text, body, status, published_at) values
  ('21000000-0000-4000-8000-0000000000b1', '11000000-0000-4000-8000-0000000000b1',
   '00000000-0000-4000-8000-0000000000b1', 'river', 'public post', 'published', now()),
  ('21000000-0000-4000-8000-0000000000b2', '11000000-0000-4000-8000-0000000000b2',
   '00000000-0000-4000-8000-0000000000b2', 'stone', 'private post', 'published', now()),
  ('21000000-0000-4000-8000-0000000000b3', '11000000-0000-4000-8000-0000000000b1',
   '00000000-0000-4000-8000-0000000000b1', 'river', 'held post', 'held', null),
  ('21000000-0000-4000-8000-0000000000b5', '11000000-0000-4000-8000-0000000000b1',
   '00000000-0000-4000-8000-0000000000b2', 'stone', 'stone public post', 'published', now());

-- ── follows, as b1 ───────────────────────────────────────────────────
set role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000b1';

insert into public.community_follows (follower_id, target_kind, target_user) values
  ('00000000-0000-4000-8000-0000000000b1', 'member', '00000000-0000-4000-8000-0000000000b2');
insert into public.community_follows (follower_id, target_kind, target_space) values
  ('00000000-0000-4000-8000-0000000000b1', 'space', '11000000-0000-4000-8000-0000000000b1');
select pg_temp.ok(
  (select count(*) = 3 from information_schema.columns
    where table_schema = 'public' and table_name = 'community_checkins'
      and column_name in ('confidence', 'resolved_at', 'resolved_by')),
  'shared check-ins carry the judge resolution columns their writer uses');

select pg_temp.ok(
  (select count(*) = 2 from public.community_follows),
  'b1 follows a member and a space, and reads own rows');

select pg_temp.raises(
  $$insert into public.community_follows (follower_id, target_kind, target_user)
    values ('00000000-0000-4000-8000-0000000000b1', 'member', '00000000-0000-4000-8000-0000000000b1')$$,
  'check', 'a member cannot follow itself');

-- follows are quiet: b2 reads nothing of b1's.
reset role; reset request.jwt.claim.sub;
set role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000b2';
select pg_temp.ok(
  (select count(*) = 0 from public.community_follows),
  'b2 sees no follow rows — quiet both ways');

-- a handle-less member cannot follow.
reset role; reset request.jwt.claim.sub;
set role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000b3';
select pg_temp.raises(
  $$insert into public.community_follows (follower_id, target_kind, target_user)
    values ('00000000-0000-4000-8000-0000000000b3', 'member', '00000000-0000-4000-8000-0000000000b1')$$,
  'row-level security', 'a member with no handle cannot follow');
reset role;

-- ── blocking drops the follow both ways, and bars a new one ──────────
insert into public.community_note_blocks (blocker_id, blocked_id) values
  ('00000000-0000-4000-8000-0000000000b2', '00000000-0000-4000-8000-0000000000b1');
select pg_temp.ok(
  (select count(*) = 1 from public.community_follows
    where target_kind = 'space'),
  'the block dropped the member follow, the space follow stays');

set role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000b1';
select pg_temp.raises(
  $$insert into public.community_follows (follower_id, target_kind, target_user)
    values ('00000000-0000-4000-8000-0000000000b1', 'member', '00000000-0000-4000-8000-0000000000b2')$$,
  'row-level security', 'a blocked pair can never follow');
reset role; reset request.jwt.claim.sub;

-- ── the check-in row ─────────────────────────────────────────────────
set role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000b1';

select pg_temp.raises(
  $$insert into public.community_checkins (user_id, handle_text, mood, line)
    values ('00000000-0000-4000-8000-0000000000b1', 'river', 'tired', 'a long week')$$,
  'row-level security', 'a shared check-in enters only through community-submit');
reset role; reset request.jwt.claim.sub;

insert into public.community_checkins (id, user_id, handle_text, mood, line) values
  ('61000000-0000-4000-8000-0000000000b1', '00000000-0000-4000-8000-0000000000b1', 'river', 'tired', 'a long week');

-- published by the service; one fresh, one stale.
update public.community_checkins set status = 'published', published_at = now()
 where id = '61000000-0000-4000-8000-0000000000b1';
insert into public.community_checkins (id, user_id, handle_text, mood, status, created_at) values
  ('61000000-0000-4000-8000-0000000000b2', '00000000-0000-4000-8000-0000000000b1', 'river', 'flat',
   'published', now() - interval '25 hours');

set role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000b2';
select pg_temp.ok(
  (select count(*) = 0 from public.community_checkins),
  'b2 is blocked with b1 — no check-ins either way');
reset role; reset request.jwt.claim.sub;

-- unblock and look again: the fresh one only.
delete from public.community_note_blocks
 where blocker_id = '00000000-0000-4000-8000-0000000000b2';

set role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000b2';
select pg_temp.ok(
  (select count(*) = 0 from public.community_checkins),
  'without a follow or shared room the row is not b2''s to read');
select public.community_set_follow('river', true);
select pg_temp.ok(
  (select count(*) = 1 and (select mood = 'tired' from public.community_checkins limit 1)
     from public.community_checkins),
  'a followed fresh published check-in is in the row, not the 25-hour one');

-- members cannot update or delete — the machine is service-owned,
-- even for the author.
reset role; reset request.jwt.claim.sub;
set role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000b1';
update public.community_checkins set mood = 'changed'
 where id = '61000000-0000-4000-8000-0000000000b1';
delete from public.community_checkins
 where id = '61000000-0000-4000-8000-0000000000b1';
select pg_temp.ok(
  (select mood = 'tired' from public.community_checkins
    where id = '61000000-0000-4000-8000-0000000000b1'),
  'the author''s own update and delete touch nothing (no policy)');
reset role; reset request.jwt.claim.sub;

-- ── followers-only threads inherit the root author's audience ───────
insert into public.community_posts (
    id, space_id, author_id, audience_owner_id, handle_text, body, status,
    audience, published_at
  ) values
  ('21000000-0000-4000-8000-0000000000b6', '11000000-0000-4000-8000-0000000000b1',
   '00000000-0000-4000-8000-0000000000b1', '00000000-0000-4000-8000-0000000000b1',
   'river', 'followers root', 'published', 'followers', now());
insert into public.community_posts (
    id, space_id, parent_id, author_id, audience_owner_id, handle_text, body,
    status, audience, published_at
  ) values
  ('21000000-0000-4000-8000-0000000000b7', '11000000-0000-4000-8000-0000000000b1',
   '21000000-0000-4000-8000-0000000000b6', '00000000-0000-4000-8000-0000000000b2',
   '00000000-0000-4000-8000-0000000000b1', 'stone', 'thread reply', 'published',
   'followers', now());

set role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000b4';
select pg_temp.ok(
  (select count(*) = 0 from public.community_posts
    where id in ('21000000-0000-4000-8000-0000000000b6',
                 '21000000-0000-4000-8000-0000000000b7')),
  'a non-follower reads neither a followers-only root nor its reply');
insert into public.community_follows (follower_id, target_kind, target_user) values
  ('00000000-0000-4000-8000-0000000000b4', 'member', '00000000-0000-4000-8000-0000000000b1');
select pg_temp.ok(
  (select count(*) = 2 from public.community_posts
    where id in ('21000000-0000-4000-8000-0000000000b6',
                 '21000000-0000-4000-8000-0000000000b7')),
  'the root author''s followers read the whole inherited thread');
reset role; reset request.jwt.claim.sub;

set role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000b1';
select pg_temp.ok(
  (select count(*) = 2 from public.community_posts
    where id in ('21000000-0000-4000-8000-0000000000b6',
                 '21000000-0000-4000-8000-0000000000b7')),
  'the root author reads every reply in their own followers-only thread');
reset role; reset request.jwt.claim.sub;

-- ── posts: hard topic and kind ───────────────────────────────────────
select pg_temp.ok(
  (select count(*) = 6 from public.community_posts where not hard_topic and kind = 'post'),
  'posts default to hard_topic false, kind post');

-- ── the topic list and the judge''s labels ──────────────────────────
select pg_temp.ok(
  (select count(*) >= 15 from public.community_topics where active),
  'the fixed topic list is seeded, bilingual rows');

set role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000b2';
select pg_temp.ok(
  (select count(*) >= 15 from public.community_topics),
  'a member reads the active topic list');
select pg_temp.raises(
  $$insert into public.community_topics (key, name_en, name_fr) values ('x', 'x', 'x')$$,
  'row-level security', 'a member cannot add to the fixed list');
select pg_temp.ok(
  (select topics = '{}' from public.community_posts
    where id = '21000000-0000-4000-8000-0000000000b1'),
  'posts default to no topic labels');
reset role; reset request.jwt.claim.sub;

-- ── the profile read ─────────────────────────────────────────────────
update public.community_handles set about = 'I write about small things.', about_status = 'held'
 where user_id = '00000000-0000-4000-8000-0000000000b1';

set role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000b2';
select pg_temp.ok(
  (select about = '' from public.community_profile('river')),
  'a held about is not on the profile');
reset role; reset request.jwt.claim.sub;

update public.community_handles set about_status = 'published'
 where user_id = '00000000-0000-4000-8000-0000000000b1';

set role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000b2';
select pg_temp.ok(
  (select about = 'I write about small things.' from public.community_profile('River')),
  'the published about is on the profile, case-insensitive');
select pg_temp.ok(
  (select count(*) = 0 from public.community_profile('nobody')),
  'an unknown handle profiles nothing');
reset role; reset request.jwt.claim.sub;

-- ── the pool ─────────────────────────────────────────────────────────
set role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000b2';
select pg_temp.ok(
  (select count(*) = 1 from public.for_you_pool()
    where id = '21000000-0000-4000-8000-0000000000b1'),
  'the pool carries the public published post');
select pg_temp.ok(
  (select count(*) = 0 from public.for_you_pool()
    where id = '21000000-0000-4000-8000-0000000000b3'),
  'the pool never carries a held post');
select pg_temp.ok(
  (select count(*) = 0 from public.for_you_pool()
    where id = '21000000-0000-4000-8000-0000000000b2'),
  'the pool keeps private-space posts b2 did not join out');

-- b1 wrote the public post and b2 blocks b1: it leaves the pool.
reset role; reset request.jwt.claim.sub;
insert into public.community_note_blocks (blocker_id, blocked_id) values
  ('00000000-0000-4000-8000-0000000000b2', '00000000-0000-4000-8000-0000000000b1');
set role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000b2';
select pg_temp.ok(
  (select count(*) = 0 from public.for_you_pool()
    where id = '21000000-0000-4000-8000-0000000000b1'),
  'a blocked author leaves the pool');
select pg_temp.ok(
  (select count(*) = 0 from public.community_posts
    where id = '21000000-0000-4000-8000-0000000000b1'),
  'a blocked author leaves direct post reads too');
select pg_temp.ok(
  (select count(*) = 0 from public.community_profile_page('river')),
  'a blocked handle leaves the profile page');
reset role; reset request.jwt.claim.sub;

set role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000b1';
select pg_temp.ok(
  (select count(*) = 0 from public.community_posts
    where id = '21000000-0000-4000-8000-0000000000b5'),
  'the block is symmetric on direct post reads');
select pg_temp.ok(
  (select count(*) = 0 from public.community_profile('stone')),
  'the block is symmetric on the profile read');
reset role; reset request.jwt.claim.sub;


-- ── phase 4: profile-page follow state and check-in gestures ─────────
delete from public.community_note_blocks
 where (blocker_id, blocked_id) in (
   ('00000000-0000-4000-8000-0000000000b2', '00000000-0000-4000-8000-0000000000b1'),
   ('00000000-0000-4000-8000-0000000000b1', '00000000-0000-4000-8000-0000000000b2')
 );

set role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000b2';
select public.community_set_follow('River', true);
select pg_temp.ok(
  (select following from public.community_profile_page('river')),
  'the profile page says when the reader follows the handle');
select pg_temp.ok(
  (select not mine from public.community_profile_page('river')),
  'another member''s profile is not mine');
insert into public.community_checkin_holds (checkin_id) values
  ('61000000-0000-4000-8000-0000000000b1');
select pg_temp.ok(
  (select count(*) = 1 from public.community_checkin_holds),
  'a reader holds a fresh published check-in');
delete from public.community_checkin_holds
 where checkin_id = '61000000-0000-4000-8000-0000000000b1';
select pg_temp.ok(
  (select count(*) = 0 from public.community_checkin_holds),
  'held can be taken back');

select public.community_set_block('river', true);
select pg_temp.ok(
  (select count(*) = 1 from public.community_note_blocks
    where blocker_id = auth.uid()),
  'a profile block is quiet and owned by the blocker');
select pg_temp.ok(
  (select count(*) = 0 from public.community_follows
    where follower_id = auth.uid() and target_kind = 'member'),
  'the block dropped the member follow');
select public.community_set_block('river', false);
select public.community_set_follow('river', true);
select public.community_set_follow('river', false);
select pg_temp.ok(
  (select not following from public.community_profile_page('river')),
  'unfollow leaves the profile quietly');
select pg_temp.ok(
  (select count(*) = 0 from public.community_checkins),
  'unfollow takes the circle out of the row');
reset role; reset request.jwt.claim.sub;

set role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000b1';
select pg_temp.ok(
  (select mine from public.community_profile_page('river')),
  'the member''s own profile says it is mine');
select public.community_take_down_checkin('61000000-0000-4000-8000-0000000000b1');
reset role; reset request.jwt.claim.sub;
select pg_temp.ok(
  (select status = 'removed' from public.community_checkins
    where id = '61000000-0000-4000-8000-0000000000b1'),
  'the author can take a shared check-in down');

-- Following's older pages ask the pool before a cursor; the first page
-- still carries the post.
insert into public.community_posts (id, space_id, author_id, handle_text, body, status, published_at) values
  ('21000000-0000-4000-8000-0000000000b4', '11000000-0000-4000-8000-0000000000b1',
   '00000000-0000-4000-8000-0000000000b1', 'river', 'older public post', 'published', now() - interval '2 days');
set role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000b2';
select pg_temp.ok(
  (select count(*) = 1 from public.for_you_pool()
    where id = '21000000-0000-4000-8000-0000000000b4'),
  'the first pool page carries an older public post');
select pg_temp.ok(
  (select count(*) = 0 from public.for_you_pool(p_before => now() - interval '1 day')
    where id = '21000000-0000-4000-8000-0000000000b1'),
  'the cursor page leaves newer posts behind');
select pg_temp.ok(
  (select count(*) = 1 from public.for_you_pool(p_before => now() - interval '1 day')
    where id = '21000000-0000-4000-8000-0000000000b4'),
  'the cursor page carries the older post');
select pg_temp.ok(
  (select count(*) = 1 from public.following_pool(p_before => now() - interval '1 day')
    where id = '21000000-0000-4000-8000-0000000000b4'),
  'following uses the same older-page cursor');
select pg_temp.ok(
  (select count(*) = 0 from public.for_you_pool(
      p_before => (select published_at from public.community_posts
        where id = '21000000-0000-4000-8000-0000000000b4'))
    where id = '21000000-0000-4000-8000-0000000000b4'),
  'the pool cursor never repeats its own post');
select pg_temp.ok(
  (select count(*) = 0 from public.following_pool(
      p_before => (select published_at from public.community_posts
        where id = '21000000-0000-4000-8000-0000000000b4'))
    where id = '21000000-0000-4000-8000-0000000000b4'),
  'the following cursor never repeats its own post');
reset role; reset request.jwt.claim.sub;

-- composer audience: followers-only is invisible until the quiet follow,
-- and never enters the square's For-you pool.
update public.community_posts set audience = 'followers'
 where id = '21000000-0000-4000-8000-0000000000b1';

set role authenticated;
set local request.jwt.claim.role = 'authenticated';
set local request.jwt.claim.sub = '00000000-0000-4000-8000-0000000000b2';
select pg_temp.ok(
  (select count(*) = 0 from public.community_posts
    where id = '21000000-0000-4000-8000-0000000000b1'),
  'a followers-only post is invisible before the follow');
select public.community_set_follow('river', true);
select pg_temp.ok(
  (select count(*) = 1 from public.community_posts
    where id = '21000000-0000-4000-8000-0000000000b1'),
  'a follower can read a followers-only post');
select pg_temp.ok(
  (select count(*) = 0 from public.for_you_pool()
    where id = '21000000-0000-4000-8000-0000000000b1'),
  'a followers-only post never enters For you');
select pg_temp.ok(
  (select count(*) = 1 from public.following_pool()
    where id = '21000000-0000-4000-8000-0000000000b1'),
  'a followers-only post reaches a quiet follower in Following');
select public.community_set_follow('river', false);
select pg_temp.ok(
  (select count(*) = 0 from public.following_pool()
    where id = '21000000-0000-4000-8000-0000000000b1'),
  'unfollowing takes the followers-only post out of Following');
reset role; reset request.jwt.claim.sub;

-- erase_member takes the social rows the feed added after the function's
-- first shape, and unlinks operational telemetry as auth deletion would.
insert into public.community_checkin_holds (checkin_id, user_id) values
  ('61000000-0000-4000-8000-0000000000b1', '00000000-0000-4000-8000-0000000000b2');
insert into public.community_follows (follower_id, target_kind, target_user) values
  ('00000000-0000-4000-8000-0000000000b2', 'member', '00000000-0000-4000-8000-0000000000b1');
insert into public.community_holds (post_id, member_id) values
  ('21000000-0000-4000-8000-0000000000b5', '00000000-0000-4000-8000-0000000000b1');
insert into public.community_saves (post_id, member_id) values
  ('21000000-0000-4000-8000-0000000000b5', '00000000-0000-4000-8000-0000000000b1');
insert into public.portal_ai_telemetry (user_id, route, outcome) values
  ('00000000-0000-4000-8000-0000000000b1', 'mira_chat', 'ok');

select public.erase_member('00000000-0000-4000-8000-0000000000b1');
select pg_temp.ok(
  (select count(*) = 0 from public.community_checkins
    where user_id = '00000000-0000-4000-8000-0000000000b1'),
  'erase_member takes shared check-ins');
select pg_temp.ok(
  (select count(*) = 0 from public.community_checkin_holds
    where checkin_id = '61000000-0000-4000-8000-0000000000b1'),
  'erase_member cascades holds left on the erased check-in');
select pg_temp.ok(
  (select count(*) = 0 from public.community_follows
    where follower_id = '00000000-0000-4000-8000-0000000000b1'
       or target_user = '00000000-0000-4000-8000-0000000000b1'),
  'erase_member takes follows in both directions');
select pg_temp.ok(
  (select count(*) = 0 from public.community_holds
    where member_id = '00000000-0000-4000-8000-0000000000b1')
  and
  (select count(*) = 0 from public.community_saves
    where member_id = '00000000-0000-4000-8000-0000000000b1'),
  'erase_member takes held and saved gestures');
select pg_temp.ok(
  (select count(*) = 0 from public.portal_ai_telemetry
    where user_id = '00000000-0000-4000-8000-0000000000b1')
  and exists (
    select 1 from public.portal_ai_telemetry
    where route = 'mira_chat' and user_id is null
  ),
  'erase_member unlinks operational AI telemetry');

rollback;
