-- Signed in is not the same as invited.
--
-- Invites self-provision: an invited email signs in with a one-time code
-- and its portal_members row is created on first visit (insert policy
-- gated on portal_invites / portal_invite_domains). That means ANY email
-- can complete the code step and hold a session — it just never gets a
-- member row. Until now, several read policies only asked for a session
-- (`to authenticated`), so an uninvited stranger could read the open
-- square's published posts, the room list, live room events, and the
-- whole knowledge corpus.
--
-- Fix: every non-owner read now also requires a member row. Owner and
-- staff branches are unchanged (owners and staff are members anyway).
-- Turning off sign-ups wouldn't work here — it would block invitees too.

create or replace function public.is_member() returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (select 1 from public.portal_members where user_id = auth.uid())
$$;
revoke all on function public.is_member() from public, anon;
grant execute on function public.is_member() to authenticated;

-- Community posts: the published branch (public rooms + joined rooms).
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

drop policy if exists community_spaces_select on public.community_spaces;
create policy community_spaces_select
  on public.community_spaces for select to authenticated
  using ((active and public.is_member()) or public.is_staff());

drop policy if exists mp_select on public.moderation_policies;
create policy mp_select
  on public.moderation_policies for select to authenticated
  using ((active and public.is_member()) or public.is_staff());

-- Live room events follow the same rule as the posts they announce.
drop policy if exists rt_space_read on realtime.messages;
create policy rt_space_read
  on realtime.messages for select to authenticated
  using (
    realtime.topic() like 'space:%'
    and public.is_member()
    and exists (
      select 1 from public.community_spaces s
      where s.id::text = substring(realtime.topic() from 7)
        and s.active
        and (
          s.is_public
          or exists (
            select 1 from public.community_space_members m
            where m.space_id = s.id and m.member_id = auth.uid()
          )
        )
    )
  );

-- Product content: members only. The library reads kind='member' rows;
-- corpus chunks (textbook excerpts, some CC BY-NC) are retrieval
-- material for Mira and stay server-side — which is what the docs
-- already promised.
drop policy if exists portal_knowledge_select_member on public.portal_knowledge;
create policy portal_knowledge_select_member on public.portal_knowledge
  for select to authenticated using (kind = 'member' and public.is_member());

drop policy if exists portal_exercises_select_member on public.portal_exercises;
create policy portal_exercises_select_member on public.portal_exercises
  for select to authenticated using (public.is_member());

drop policy if exists portal_paths_select_member on public.portal_paths;
create policy portal_paths_select_member on public.portal_paths
  for select to authenticated using (public.is_member());

drop policy if exists portal_path_steps_select_member on public.portal_path_steps;
create policy portal_path_steps_select_member on public.portal_path_steps
  for select to authenticated using (public.is_member());
