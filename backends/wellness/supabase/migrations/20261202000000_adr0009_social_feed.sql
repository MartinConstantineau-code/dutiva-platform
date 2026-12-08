-- ADR-0009 phase 1: the social feed's server surface.
-- * community_follows — quiet following of members (by their author id,
--   as posts already carry it) and spaces. Never announced, no counts,
--   no list of who follows whom: the follower owns their rows. A block
--   drops the follow both ways (trigger) and a blocked pair can never
--   follow (insert check), per ADR-0009 decision 5.
-- * community_checkins — the check-in row: one mood word, at most one
--   line, shared through the same fail-closed status machine as posts
--   (held first; the moderation pipeline publishes), gone after 24
--   hours. Read policy windows on created_at, so expiry needs no sweep.
-- * community_posts: hard_topic (the server's mark for self-harm or
--   suicide content — never chosen for For you) and kind ('post' |
--   'milestone', the profile-milestone style).
-- * community_handles: the profile's about line, moderated like a post
--   (about_status none → held → published|rejected).
-- * community_profile(handle): the safe public read — handle and a
--   published about only. Handles stay owner+staff under RLS; the
--   profile never leaks status, ids, counts or dates.
-- * for_you_pool(): the canonical pool ADR-0009 decision 2 ranks on the
--   device — published posts from public spaces, joined spaces and
--   followed members, recent first, blocked authors out, hard_topic
--   carried so the device keeps it out of For you. Security invoker:
--   post visibility stays RLS's own.

-- ── Blocked pairs, readable both ways under RLS ────────────────────────
-- community_note_blocks is blocker-readable only, so a policy that must
-- know whether *either* direction is blocked needs this definer helper.
create or replace function public.is_blocked_pair(a uuid, b uuid) returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  select exists (
    select 1 from public.community_note_blocks x
    where (x.blocker_id = a and x.blocked_id = b)
       or (x.blocker_id = b and x.blocked_id = a)
  )
$$;
revoke all on function public.is_blocked_pair(uuid, uuid) from public;
revoke all on function public.is_blocked_pair(uuid, uuid) from anon;
grant execute on function public.is_blocked_pair(uuid, uuid) to authenticated;

-- ── Follows ────────────────────────────────────────────────────────────
create table public.community_follows (
  id uuid primary key default gen_random_uuid(),
  follower_id uuid not null references auth.users (id) on delete cascade,
  target_kind text not null check (target_kind in ('member', 'space')),
  target_user uuid references auth.users (id) on delete cascade,
  target_space uuid references public.community_spaces (id) on delete cascade,
  created_at timestamptz not null default now(),
  check (
    (target_kind = 'member' and target_user is not null and target_space is null)
    or (target_kind = 'space' and target_space is not null and target_user is null)
  ),
  check (target_user is null or target_user <> follower_id)
);
alter table public.community_follows enable row level security;
create unique index community_follows_member_key
  on public.community_follows (follower_id, target_user) where target_kind = 'member';
create unique index community_follows_space_key
  on public.community_follows (follower_id, target_space) where target_kind = 'space';
create index community_follows_target_user on public.community_follows (target_user);
create index community_follows_target_space on public.community_follows (target_space);

comment on table public.community_follows is
  'Quiet follows (ADR-0009 decision 5): the followed member is never told, nobody sees who follows whom, no counts. The follower owns their rows.';

create policy cf_select_own
  on public.community_follows for select to authenticated
  using (follower_id = auth.uid() or public.is_staff());

create policy cf_insert_own
  on public.community_follows for insert to authenticated
  with check (
    follower_id = auth.uid()
    and exists (
      select 1 from public.community_handles h
      where h.user_id = auth.uid() and h.status = 'active'
    )
    and (
      target_kind = 'space'
      or not public.is_blocked_pair(auth.uid(), target_user)
    )
    and (
      target_kind = 'member'
      or exists (
        select 1 from public.community_spaces s
        where s.id = target_space and s.active
      )
    )
  );

create policy cf_delete_own
  on public.community_follows for delete to authenticated
  using (follower_id = auth.uid());

-- A block drops the follow both ways, quietly.
create or replace function public.on_block_drop_follows() returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  delete from public.community_follows
  where target_kind = 'member'
    and (
      (follower_id = new.blocker_id and target_user = new.blocked_id)
      or (follower_id = new.blocked_id and target_user = new.blocker_id)
    );
  return new;
end $$;

create trigger community_block_drops_follows
  after insert on public.community_note_blocks
  for each row execute function public.on_block_drop_follows();

-- ── Shared check-ins (the row that fades) ──────────────────────────────
create table public.community_checkins (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  handle_text text not null,
  mood text not null check (char_length(mood) between 1 and 40),
  line text check (line is null or char_length(line) <= 280),
  lang text not null default 'en' check (lang in ('en', 'fr')),
  status text not null default 'held'
    check (status in ('held', 'published', 'removed', 'rejected', 'hidden')),
  status_reason text,
  category text,
  severity text,
  created_at timestamptz not null default now(),
  published_at timestamptz
);
alter table public.community_checkins enable row level security;
create index community_checkins_fresh on public.community_checkins (created_at);

comment on table public.community_checkins is
  'ADR-0009 decision 4: one mood word and at most one line, shared through moderation, gone after 24 hours (the read window). No counts, no reactions.';

-- Fresh published check-ins are readable by members with an active
-- handle, except from authors the reader is blocked with either way.
create policy cc_select
  on public.community_checkins for select to authenticated
  using (
    public.is_staff()
    or user_id = auth.uid()
    or (
      status = 'published'
      and created_at > now() - interval '24 hours'
      and exists (
        select 1 from public.community_handles h
        where h.user_id = auth.uid() and h.status = 'active'
      )
      and not public.is_blocked_pair(auth.uid(), user_id)
    )
  );

create policy cc_insert_own
  on public.community_checkins for insert to authenticated
  with check (
    user_id = auth.uid()
    and status = 'held'
    and exists (
      select 1 from public.community_handles h
      where h.user_id = auth.uid() and h.status = 'active'
    )
    and handle_text = (select handle from public.community_handles where user_id = auth.uid())
  );

-- No member update or delete: the status machine is service-owned, and
-- a check-in is gone after 24 hours anyway.

-- ── Posts: hard topics and kinds ───────────────────────────────────────
alter table public.community_posts
  add column hard_topic boolean not null default false,
  add column kind text not null default 'post' check (kind in ('post', 'milestone'));

comment on column public.community_posts.hard_topic is
  'The server marked this post as about self-harm or suicide. Never chosen for For you (ADR-0009 decision 2); shown in rooms and Following under the safe-messaging cover.';

create index community_posts_published_at on public.community_posts (published_at desc)
  where status = 'published';

-- ── Profiles: the about line, moderated ────────────────────────────────
alter table public.community_handles
  add column about text not null default '',
  add column about_status text not null default 'none'
    check (about_status in ('none', 'held', 'published', 'rejected'));

-- The safe public read. Handles themselves stay owner+staff under RLS:
-- this definer returns only what ADR-0009 decision 6 allows — the
-- handle and a published about line. No counts, no trust, no dates,
-- nothing of the private face.
create or replace function public.community_profile(p_handle text)
returns table (handle text, about text)
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  select h.handle,
         case when h.about_status = 'published' then h.about else '' end
  from public.community_handles h
  where lower(h.handle) = lower(p_handle)
    and h.status = 'active'
    and exists (
      select 1 from public.community_handles mine
      where mine.user_id = auth.uid() and mine.status = 'active'
    )
$$;
revoke all on function public.community_profile(text) from public;
revoke all on function public.community_profile(text) from anon;
grant execute on function public.community_profile(text) to authenticated;

-- ── The For you pool ───────────────────────────────────────────────────
-- Security invoker: post visibility stays exactly what RLS allows. The
-- pool is published posts in public spaces, joined spaces or written by
-- followed members, recent first — never ranked, never filtered by the
-- member's topics (that happens on the device, in the vault).
create or replace function public.for_you_pool(max_age interval default '14 days', lim int default 200)
returns setof public.community_posts
language sql
stable
security invoker
set search_path = pg_catalog, public
as $$
  select p.*
  from public.community_posts p
  where p.status = 'published'
    and p.published_at > now() - max_age
    and not public.is_blocked_pair(auth.uid(), p.author_id)
    and (
      exists (
        select 1 from public.community_spaces s
        where s.id = p.space_id and s.is_public and s.active
      )
      or exists (
        select 1 from public.community_space_members m
        where m.space_id = p.space_id and m.member_id = auth.uid()
      )
      or exists (
        select 1 from public.community_follows f
        where f.follower_id = auth.uid()
          and f.target_kind = 'member'
          and f.target_user = p.author_id
      )
    )
  order by p.published_at desc
  limit greatest(1, least(lim, 500))
$$;
revoke all on function public.for_you_pool(interval, int) from public;
revoke all on function public.for_you_pool(interval, int) from anon;
grant execute on function public.for_you_pool(interval, int) to authenticated;
