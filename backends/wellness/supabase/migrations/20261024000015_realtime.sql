-- Realtime (spec: docs/wiki/Community.md) — postgres_changes behind
-- Realtime Authorization: private channels gated by realtime.messages
-- select policies at join, then each delivered row is filtered again by
-- the table's own RLS under the subscriber's JWT. The broadcast pings
-- die — the database itself is the signal now. A denied subscribe or a
-- filtered row falls back to the client poll, never to exposure.

alter publication supabase_realtime add table public.community_posts;
alter publication supabase_realtime add table public.community_note_requests;
alter publication supabase_realtime add table public.community_note_messages;

-- Channel topics (postgres_changes only — clients never broadcast):
--   space:<uuid>        room feed + its threads (filter parent_id client-side)
--   note-thread:<uuid>  one private thread — participants only
--   member:<uuid>       one's own inbox signal — self only

create policy rt_space_read
  on realtime.messages for select to authenticated
  using (
    realtime.topic() like 'space:%'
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

create policy rt_note_thread_read
  on realtime.messages for select to authenticated
  using (
    realtime.topic() like 'note-thread:%'
    and exists (
      select 1 from public.community_note_threads t
      where t.id::text = substring(realtime.topic() from 13)
        and (t.member_a = auth.uid() or t.member_b = auth.uid())
    )
  );

create policy rt_member_read
  on realtime.messages for select to authenticated
  using (realtime.topic() = 'member:' || auth.uid()::text);

-- Staff can sit on any topic — the console sees what members see.
create policy rt_staff_read
  on realtime.messages for select to authenticated
  using (public.is_staff());
