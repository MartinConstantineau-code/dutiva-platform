-- Feed pool cursors carry the post id as their tie-breaker.
--
-- The strict timestamp-only boundary added in
-- 20261212000001_community_boundaries_erasure.sql removed repeated rows, but
-- a page ending inside an equal-published_at group then skipped the rest of
-- that group. The trailing id argument is optional so an older client's
-- timestamp-only call keeps its legacy boundary exactly.

drop function if exists public.for_you_pool(interval, int, timestamptz);
drop function if exists public.following_pool(interval, int, timestamptz);

create function public.for_you_pool(max_age interval default '14 days', lim int default 200, p_before timestamptz default null, p_before_id uuid default null)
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
    and (
      p_before is null
      or p.published_at < p_before
      or (p_before_id is not null and p.published_at = p_before and p.id < p_before_id)
    )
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
  order by p.published_at desc, p.id desc
  limit greatest(1, least(lim, 500))
$$;

create function public.following_pool(max_age interval default '14 days', lim int default 30, p_before timestamptz default null, p_before_id uuid default null)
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
    and (
      p_before is null
      or p.published_at < p_before
      or (p_before_id is not null and p.published_at = p_before and p.id < p_before_id)
    )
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
  order by p.published_at desc, p.id desc
  limit greatest(1, least(lim, 500))
$$;

revoke all on function public.for_you_pool(interval, int, timestamptz, uuid) from public;
revoke all on function public.for_you_pool(interval, int, timestamptz, uuid) from anon;
grant execute on function public.for_you_pool(interval, int, timestamptz, uuid) to authenticated;

revoke all on function public.following_pool(interval, int, timestamptz, uuid) from public;
revoke all on function public.following_pool(interval, int, timestamptz, uuid) from anon;
grant execute on function public.following_pool(interval, int, timestamptz, uuid) to authenticated;

create index if not exists community_posts_published_id_keyset
  on public.community_posts (published_at desc, id desc)
  where parent_id is null;
