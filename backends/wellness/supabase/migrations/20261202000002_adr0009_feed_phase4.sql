-- ADR-0009 phase 4: the member-facing reads and writes the feed needs
-- for quiet follows, profiles and the shared check-in row.
--
-- The first social-feed migration deliberately exposed only the safe
-- public shape. Handles are the public identifier, so these functions
-- resolve them server-side: a member id never has to leave the rows it
-- already appears on, and nobody can enumerate who follows whom.


-- Composer audience (ADR-0009, section 2): square or only the author's
-- followers. Replies inherit their thread socially; the column's default
-- keeps existing rows square-visible.
alter table public.community_posts
  add column audience text not null default 'square' check (audience in ('square', 'followers')),
  add column milestone_on date;

comment on column public.community_posts.milestone_on is
  'The date the member chose for a shared milestone (kind milestone); never a join or publish date.';

drop policy if exists cp_select on public.community_posts;
create policy cp_select
  on public.community_posts for select to authenticated
  using (
    public.is_staff()
    or author_id = auth.uid()
    or (
      status = 'published'
      and public.is_member()
      and (
        audience = 'square'
        or exists (
          select 1 from public.community_follows f
          where f.follower_id = auth.uid()
            and f.target_kind = 'member'
            and f.target_user = community_posts.author_id
        )
      )
      and (
        exists (
          select 1 from public.community_spaces s
          where s.id = community_posts.space_id and s.is_public and s.active
        )
        or exists (
          select 1 from public.community_space_members m
          where m.space_id = community_posts.space_id
            and m.member_id = auth.uid()
        )
      )
    )
  );

-- For you stays the square's pool; a followers-only post reaches the
-- member through Following, where the audience promise reads.
drop function if exists public.for_you_pool(interval, int);
create function public.for_you_pool(max_age interval default '14 days', lim int default 200, p_before timestamptz default null)
returns setof public.community_posts
language sql
stable
security invoker
set search_path = pg_catalog, public
as $$
  select p.*
  from public.community_posts p
  where p.status = 'published'
    and p.audience = 'square'
    and p.parent_id is null
    and p.published_at > now() - max_age
    and (p_before is null or p.published_at <= p_before)
    and not public.is_blocked_pair(auth.uid(), p.author_id)
    and (
      exists (
        select 1 from public.community_spaces s
        where s.id = p.space_id and s.is_public and s.active
      )
      or exists (
        select 1 from public.community_space_members sm
        where sm.space_id = p.space_id and sm.member_id = auth.uid()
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
revoke all on function public.for_you_pool(interval, int, timestamptz) from public;
revoke all on function public.for_you_pool(interval, int, timestamptz) from anon;
grant execute on function public.for_you_pool(interval, int, timestamptz) to authenticated;

-- Following is posting order over what the member chose: the public
-- square, joined rooms and followed members. Followers-only posts enter
-- here only through that quiet follow; they never enter For you.
create or replace function public.following_pool(max_age interval default '14 days', lim int default 30, p_before timestamptz default null)
returns setof public.community_posts
language sql
stable
security invoker
set search_path = pg_catalog, public
as $$
  select p.*
  from public.community_posts p
  where p.status = 'published'
    and p.parent_id is null
    and p.published_at > now() - max_age
    and (p_before is null or p.published_at <= p_before)
    and not public.is_blocked_pair(auth.uid(), p.author_id)
    and (
      (
        p.audience = 'square'
        and (
          exists (
            select 1 from public.community_spaces s
            where s.id = p.space_id and s.is_public and s.active
          )
          or exists (
            select 1 from public.community_space_members sm
            where sm.space_id = p.space_id and sm.member_id = auth.uid()
          )
          or exists (
            select 1 from public.community_follows f
            where f.follower_id = auth.uid()
              and f.target_kind = 'member'
              and f.target_user = p.author_id
          )
        )
      )
      or (
        p.audience = 'followers'
        and exists (
          select 1 from public.community_follows f
          where f.follower_id = auth.uid()
            and f.target_kind = 'member'
            and f.target_user = p.author_id
        )
      )
    )
  order by p.published_at desc
  limit greatest(1, least(lim, 500))
$$;
revoke all on function public.following_pool(interval, int, timestamptz) from public;
revoke all on function public.following_pool(interval, int, timestamptz) from anon;
grant execute on function public.following_pool(interval, int, timestamptz) to authenticated;


-- Block or unblock by the public handle. The block itself already lives
-- in community_note_blocks and its trigger drops follows both ways; this
-- narrow function only resolves the handle, so ids never cross to the
-- client. Nobody is told.
create or replace function public.community_set_block(p_handle text, p_block boolean)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  target uuid;
begin
  select h.user_id into target
  from public.community_handles h
  where lower(h.handle) = lower(p_handle)
    and h.status = 'active';
  if target is null then
    raise exception 'not_found';
  end if;
  if target = auth.uid() then
    raise exception 'cannot_block_self';
  end if;

  if p_block then
    insert into public.community_note_blocks (blocker_id, blocked_id)
    values (auth.uid(), target)
    on conflict do nothing;
  else
    delete from public.community_note_blocks
    where blocker_id = auth.uid()
      and blocked_id = target;
  end if;
end $$;
revoke all on function public.community_set_block(text, boolean) from public;
revoke all on function public.community_set_block(text, boolean) from anon;
grant execute on function public.community_set_block(text, boolean) to authenticated;

-- Held on a shared check-in: the same quiet gesture as on a post. It is
-- not a reaction count and nobody is told; the reader's own row only
-- tells the client whether the action is already on.
create table public.community_checkin_holds (
  id uuid primary key default gen_random_uuid(),
  checkin_id uuid not null references public.community_checkins (id) on delete cascade,
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  created_at timestamptz not null default now()
);
alter table public.community_checkin_holds enable row level security;
create unique index community_checkin_holds_once
  on public.community_checkin_holds (checkin_id, user_id);

comment on table public.community_checkin_holds is
  'Quiet held gestures on shared check-ins (ADR-0009). No counts, no list of who; the reader owns only their own row.';

create policy cch_select_own
  on public.community_checkin_holds for select to authenticated
  using (user_id = auth.uid() or public.is_staff());

create policy cch_insert_own
  on public.community_checkin_holds for insert to authenticated
  with check (
    user_id = auth.uid()
    and exists (
      select 1 from public.community_handles h
      where h.user_id = auth.uid() and h.status = 'active'
    )
    and exists (
      select 1 from public.community_checkins c
      where c.id = checkin_id
        and c.status = 'published'
        and c.created_at > now() - interval '24 hours'
        and not public.is_blocked_pair(auth.uid(), c.user_id)
    )
  );

create policy cch_delete_own
  on public.community_checkin_holds for delete to authenticated
  using (user_id = auth.uid());


-- Check-ins join the moderation ledger; the judge writes confidence and
-- resolution just as it does on posts.
alter table public.community_checkins
  add column confidence double precision,
  add column resolved_at timestamptz,
  add column resolved_by text;

alter table public.moderation_queue
  drop constraint moderation_queue_subject_type_check;
alter table public.moderation_queue
  add constraint moderation_queue_subject_type_check
  check (subject_type in ('post', 'handle', 'note_request', 'note_message', 'checkin'));

alter table public.moderation_events
  drop constraint moderation_events_subject_type_check;
alter table public.moderation_events
  add constraint moderation_events_subject_type_check
  check (subject_type in ('post', 'handle', 'note_request', 'note_message', 'checkin'));

-- A profile page is still only what ADR-0009 decision 6 allows: the
-- handle, a published about line, whether the reader follows it, and
-- whether it is the reader's own. No counts, dates, trust or ids.
create or replace function public.community_profile_page(p_handle text)
returns table (handle text, about text, following boolean, mine boolean)
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  select h.handle,
         case when h.about_status = 'published' then h.about else '' end,
         exists (
           select 1 from public.community_follows f
           where f.follower_id = auth.uid()
             and f.target_kind = 'member'
             and f.target_user = h.user_id
         ),
         h.user_id = auth.uid()
  from public.community_handles h
  where lower(h.handle) = lower(p_handle)
    and h.status = 'active'
    and exists (
      select 1 from public.community_handles mine
      where mine.user_id = auth.uid() and mine.status = 'active'
    )
$$;
revoke all on function public.community_profile_page(text) from public;
revoke all on function public.community_profile_page(text) from anon;
grant execute on function public.community_profile_page(text) to authenticated;

-- Follow or unfollow by the public handle. The server resolves the
-- handle, applies the same rules as the table policies, and returns
-- nothing; the followed member is never told.
create or replace function public.community_set_follow(p_handle text, p_follow boolean)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  target uuid;
begin
  select h.user_id into target
  from public.community_handles h
  where lower(h.handle) = lower(p_handle)
    and h.status = 'active';
  if target is null then
    raise exception 'not_found';
  end if;
  if target = auth.uid() then
    raise exception 'cannot_follow_self';
  end if;
  if not exists (
    select 1 from public.community_handles mine
    where mine.user_id = auth.uid() and mine.status = 'active'
  ) then
    raise exception 'no_handle';
  end if;
  if public.is_blocked_pair(auth.uid(), target) then
    raise exception 'blocked';
  end if;

  if p_follow then
    insert into public.community_follows (follower_id, target_kind, target_user)
    values (auth.uid(), 'member', target)
    on conflict do nothing;
  else
    delete from public.community_follows
    where follower_id = auth.uid()
      and target_kind = 'member'
      and target_user = target;
  end if;
end $$;
revoke all on function public.community_set_follow(text, boolean) from public;
revoke all on function public.community_set_follow(text, boolean) from anon;
grant execute on function public.community_set_follow(text, boolean) to authenticated;

-- The author can take their shared check-in down before the row's day
-- ends. The status machine stays service-owned otherwise.
create or replace function public.community_take_down_checkin(p_checkin uuid)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  update public.community_checkins c
     set status = 'removed'
   where c.id = p_checkin
     and c.user_id = auth.uid()
     and c.status in ('held', 'published');
  if not found then
    raise exception 'not_found';
  end if;
end $$;
revoke all on function public.community_take_down_checkin(uuid) from public;
revoke all on function public.community_take_down_checkin(uuid) from anon;
grant execute on function public.community_take_down_checkin(uuid) to authenticated;

-- The row is not the square: ADR-0009 section 4 limits the other circles
-- to people the reader follows and people sharing one of their joined
-- rooms. Those facts sit behind member-only RLS, so the policy asks two
-- narrow definer predicates; neither exposes a row, an id list or a count.
create or replace function public.is_following_member(p_follower uuid, p_target uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  select exists (
    select 1 from public.community_follows f
    where f.follower_id = p_follower
      and f.target_kind = 'member'
      and f.target_user = p_target
  )
$$;
revoke all on function public.is_following_member(uuid, uuid) from public;
revoke all on function public.is_following_member(uuid, uuid) from anon;
grant execute on function public.is_following_member(uuid, uuid) to authenticated;

create or replace function public.shares_community_space(p_first uuid, p_second uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  select exists (
    select 1
    from public.community_space_members a
    join public.community_space_members b on b.space_id = a.space_id
    where a.member_id = p_first
      and b.member_id = p_second
  )
$$;
revoke all on function public.shares_community_space(uuid, uuid) from public;
revoke all on function public.shares_community_space(uuid, uuid) from anon;
grant execute on function public.shares_community_space(uuid, uuid) to authenticated;

drop policy if exists cc_select on public.community_checkins;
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
      and (
        public.is_following_member(auth.uid(), user_id)
        or public.shares_community_space(auth.uid(), user_id)
      )
    )
  );
