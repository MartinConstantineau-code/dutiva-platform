-- Community block boundaries, canonical handle subjects, and complete
-- account erasure.
--
-- 1. A block says neither member sees the other in the community. The For
--    you pools already enforced it; direct room/thread/profile reads did
--    not. Put the rule in post RLS and in both profile RPCs.
-- 2. Handle moderation subjects are the member's auth user id (the form
--    community-review resolves and sanctions). A first about-line pass
--    used community_handles.id instead, making those queue rows
--    unresolvable; canonicalize existing rows.
-- 3. erase_member is the one-transaction boundary before auth deletion.
--    Take the ADR-0009 social rows added after it, include check-in
--    moderation subjects, and unlink operational AI telemetry the same
--    way auth deletion eventually would.
-- 4. Held and saved gestures are member-owned rows, as the rest of the
--    member-owned writes already are: the owner defaults to the caller.
--    Without the default the client's insert, which rightly names only
--    the post, cannot be written at all.
-- 5. Feed cursors are strictly before the post they continue from; an
--    inclusive boundary repeated the page's first post.
-- 6. Replies inherit their root thread's audience and owner, so a
--    followers-only thread stays with the root author's followers.
-- 7. Direct report writes carry the same reason and note shape the
--    clients enforce; habit and record content carries its documented
--    length ceiling at the database boundary too.
-- 8. The adult declaration is versioned, server-dated and immutable once
--    written; client metadata cannot backdate or retract it.
-- 9. One open private-note request per unordered pair is a database
--    invariant, not only a pre-insert read.
-- 10. Shared check-ins enter only through community-submit; a direct
--     held row could not publish but could fill storage nobody would read.
-- 11. A shared check-in left unreviewed through its day expires closed
--     instead of keeping a digest item open forever.

begin;

-- ── 0. gesture ownership and cursor boundaries ────────────────────────

alter table public.community_holds
  alter column member_id set default auth.uid();
alter table public.community_saves
  alter column member_id set default auth.uid();

-- A shared check-in is member-authored content, so it enters only through
-- community-submit, never as a direct row write. The old direct insert was
-- constrained to 'held', so it could not self-publish, but it could fill the
-- table with rows nobody would ever read.
drop policy if exists cc_insert_own on public.community_checkins;

-- The row itself fades after 24 hours, but without an expired state an
-- unreviewed held check-in and its digest item stayed open forever.
alter table public.community_checkins
  drop constraint if exists community_checkins_status_check;
alter table public.community_checkins
  add constraint community_checkins_status_check
  check (status in ('held', 'published', 'removed', 'rejected', 'hidden', 'expired'));

-- Replies inherit their thread's audience socially. A bare audience
-- column cannot say whose followers those are once the reply has another
-- author, so the post carries the audience's owner (the root author).
alter table public.community_posts
  add column if not exists audience_owner_id uuid references auth.users(id) on delete cascade;
update public.community_posts child
   set audience = parent.audience,
       audience_owner_id = parent.author_id
  from public.community_posts parent
 where child.parent_id = parent.id;
update public.community_posts
   set audience_owner_id = author_id
 where parent_id is null
   and audience_owner_id is null;

-- Member content writes are direct owner writes, so the database carries
-- the same length contract the core enforces. NOT VALID keeps any row an
-- older client already wrote readable while every new write is checked.
alter table public.portal_habits
  add constraint portal_habits_name_length
  check (char_length(name) <= 200) not valid;
alter table public.portal_health_items
  add constraint portal_health_items_title_length
  check (char_length(title) <= 300) not valid,
  add constraint portal_health_items_note_length
  check (
    detail is null
    or jsonb_typeof(detail) <> 'object'
    or detail ->> 'note' is null
    or char_length(detail ->> 'note') <= 2000
  ) not valid;

alter table public.portal_journal_entries
  add constraint portal_journal_entries_body_length
  check (char_length(body) <= 20000) not valid;

-- Cold contact says one open request per pair at a time. The edge
-- function checked that in a read before its insert, which two
-- simultaneous requests could both pass. Make the pair canonical and let
-- the database decide; resolved requests do not block a later one.
with ranked as (
  select id,
         row_number() over (
           partition by least(sender_id, recipient_id), greatest(sender_id, recipient_id)
           order by created_at desc, id desc
         ) as pair_rank
  from public.community_note_requests
  where status in ('held', 'pending')
)
update public.community_note_requests r
   set status = 'expired', resolved_at = now(), resolved_by = 'system'
  from ranked
 where r.id = ranked.id
   and ranked.pair_rank > 1;

create unique index if not exists cnr_open_pair_dedupe
  on public.community_note_requests (
    (least(sender_id, recipient_id)),
    (greatest(sender_id, recipient_id))
  )
  where status in ('held', 'pending');

-- Reports are one of the few moderation writes still made directly
-- through RLS. Give the database the same shape the UI gives honest
-- clients; NOT VALID leaves any pre-existing long or legacy note readable
-- while every new write is checked.
alter table public.community_reports
  add constraint community_reports_reason_check
  check (reason in ('harm', 'abuse', 'privacy', 'spam', 'other')) not valid,
  add constraint community_reports_note_length
  check (note is null or char_length(note) <= 280) not valid;
alter table public.community_note_reports
  add constraint community_note_reports_note_length
  check (note is null or char_length(note) <= 280) not valid;

-- A handle's declaration names the same text version. The edge function
-- is the only writer, but the database carries the invariant too.
alter table public.community_handles
  drop constraint if exists community_handles_adult_declaration_record;
alter table public.community_handles
  add constraint community_handles_adult_declaration_record check (
    accepted_adult_declaration = false
    or (
      adult_declaration_at is not null
      and adult_declaration_version = '2026-12-10'
    )
  ) not valid;

-- New accounts must carry the declaration text version the product
-- showed, and the declaration time is the server's clock — never the
-- client's. Replace the first trigger rather than trusting sign-up
-- metadata as sent.
create or replace function public.portal_require_adult_declaration()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if coalesce(new.raw_user_meta_data ->> 'adult_declared', '') <> 'true'
     or coalesce(new.raw_user_meta_data ->> 'adult_declaration_version', '') <> '2026-12-10' then
    raise exception 'adult_required' using errcode = '22023';
  end if;
  new.raw_user_meta_data := coalesce(new.raw_user_meta_data, '{}'::jsonb)
    || jsonb_build_object('adult_declaration_at', now());
  return new;
end;
$$;

-- The sign-up declaration is a record, not a preference. GoTrue user
-- metadata is otherwise member-editable, so keep the declaration's three
-- fields as they were written once the account carries one.
create or replace function public.portal_protect_adult_declaration()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if coalesce(old.raw_user_meta_data ->> 'adult_declared', '') = 'true' then
    new.raw_user_meta_data := coalesce(new.raw_user_meta_data, '{}'::jsonb)
      || jsonb_build_object(
        'adult_declared', old.raw_user_meta_data -> 'adult_declared',
        'adult_declaration_version', old.raw_user_meta_data -> 'adult_declaration_version',
        'adult_declaration_at', old.raw_user_meta_data -> 'adult_declaration_at'
      );
  end if;
  return new;
end;
$$;

drop trigger if exists portal_protect_adult_declaration on auth.users;
create trigger portal_protect_adult_declaration
  before update on auth.users
  for each row execute function public.portal_protect_adult_declaration();

-- ── 1. blocked pairs leave direct community reads ─────────────────────

drop policy cp_select on public.community_posts;
create policy cp_select
  on public.community_posts for select to authenticated
  using (
    public.is_staff()
    or author_id = auth.uid()
    or (
      status = 'published'
      and public.is_member()
      and not public.is_blocked_pair(auth.uid(), community_posts.author_id)
      and (
        audience = 'square'
        or coalesce(community_posts.audience_owner_id, community_posts.author_id) = auth.uid()
        or exists (
          select 1 from public.community_follows f
          where f.follower_id = auth.uid()
            and f.target_kind = 'member'
            and f.target_user = coalesce(community_posts.audience_owner_id, community_posts.author_id)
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
    and not public.is_blocked_pair(auth.uid(), h.user_id)
    and exists (
      select 1 from public.community_handles mine
      where mine.user_id = auth.uid() and mine.status = 'active'
    )
$$;
revoke all on function public.community_profile(text) from public;
revoke all on function public.community_profile(text) from anon;
grant execute on function public.community_profile(text) to authenticated;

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
    and not public.is_blocked_pair(auth.uid(), h.user_id)
    and exists (
      select 1 from public.community_handles mine
      where mine.user_id = auth.uid() and mine.status = 'active'
    )
$$;
revoke all on function public.community_profile_page(text) from public;
revoke all on function public.community_profile_page(text) from anon;
grant execute on function public.community_profile_page(text) to authenticated;

-- ── 2. handle moderation subjects are auth user ids ───────────────────

-- If both forms somehow opened the same kind for one handle, keep the
-- canonical row and fold the mis-keyed duplicate away before updating.
delete from public.moderation_queue q
using public.community_handles h
where q.subject_type = 'handle'
  and q.subject_id = h.id
  and q.state = 'open'
  and exists (
    select 1 from public.moderation_queue canonical
    where canonical.subject_type = 'handle'
      and canonical.subject_id = h.user_id
      and canonical.kind = q.kind
      and canonical.state = 'open'
  );

update public.moderation_queue q
   set subject_id = h.user_id
  from public.community_handles h
 where q.subject_type = 'handle'
   and q.subject_id = h.id;

update public.moderation_events e
   set subject_id = h.user_id
  from public.community_handles h
 where e.subject_type = 'handle'
   and e.subject_id = h.id;

-- ── 3. erasure covers the whole member boundary ───────────────────────

create or replace function public.erase_member(uid uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  subjects uuid[];
begin
  select coalesce(array_agg(id), '{}') into subjects from (
    select id from public.community_posts where author_id = uid
    union all select id from public.community_handles where user_id = uid
    -- Handle subjects are canonically the auth user id; keep both forms
    -- in the sweep so rows written before canonicalization go too.
    union all select user_id from public.community_handles where user_id = uid
    union all select id from public.community_note_requests where sender_id = uid
    union all select id from public.community_note_messages where author_id = uid
    union all select id from public.community_checkins where user_id = uid
  ) s;

  delete from public.moderation_events where subject_id = any (subjects);
  delete from public.moderation_queue where subject_id = any (subjects);
  update public.moderation_queue set resolved_by = null where resolved_by = uid;

  delete from public.portal_guide_markers where user_id = uid;
  delete from public.portal_guide_versions where user_id = uid;
  delete from public.portal_guide_lines where user_id = uid;
  delete from public.portal_guide_sections where user_id = uid;

  delete from public.portal_entitlements where user_id = uid;
  delete from public.portal_mira_turns where user_id = uid;
  delete from public.portal_sync_tombstones where user_id = uid;
  delete from public.portal_mira_feedback where user_id = uid;
  delete from public.portal_voice_permits where user_id = uid;
  delete from public.portal_voice_trusted_texts where user_id = uid;
  delete from public.portal_chat_messages where user_id = uid;
  delete from public.portal_chat_threads where user_id = uid;
  delete from public.portal_mira_memories where user_id = uid;
  delete from public.portal_memory_items where user_id = uid;
  delete from public.portal_memory_consent_receipts where user_id = uid;
  delete from public.portal_memory_consent_epoch where user_id = uid;
  delete from public.portal_mira_letters where user_id = uid;
  delete from public.portal_embeddings where user_id = uid;
  delete from public.portal_screenings where user_id = uid;
  delete from public.portal_exercise_runs where user_id = uid;
  delete from public.portal_path_enrollments where user_id = uid;
  delete from public.portal_journal_entries where user_id = uid;
  delete from public.portal_health_items where user_id = uid;
  delete from public.portal_habit_logs where user_id = uid;
  delete from public.portal_habits where user_id = uid;
  delete from public.portal_checkins where user_id = uid;
  delete from public.portal_notification_prefs where user_id = uid;
  delete from public.portal_push_subscriptions where user_id = uid;
  delete from public.portal_device_tokens where user_id = uid;
  delete from public.portal_rate_events where user_id = uid;
  -- Operational telemetry is cost/safety metadata, never content. The
  -- schema's own auth cascade unlinks it; do the same inside the one
  -- erasure transaction instead of leaving the member id attached meanwhile.
  update public.portal_ai_telemetry set user_id = null where user_id = uid;

  delete from public.community_checkin_holds where user_id = uid;
  delete from public.community_checkins where user_id = uid;
  delete from public.community_holds where member_id = uid;
  delete from public.community_saves where member_id = uid;
  delete from public.community_follows where follower_id = uid or target_user = uid;
  delete from public.community_note_reports where reporter_id = uid;
  delete from public.community_note_blocks where blocker_id = uid or blocked_id = uid;
  delete from public.community_note_messages where author_id = uid;
  delete from public.community_note_requests where sender_id = uid or recipient_id = uid;
  delete from public.community_note_threads where member_a = uid or member_b = uid;
  delete from public.community_reports where reporter_id = uid;
  delete from public.community_posts where author_id = uid;
  delete from public.community_space_members where member_id = uid;
  delete from public.community_handles where user_id = uid;
  delete from public.member_standing where user_id = uid;

  delete from public.portal_members where user_id = uid;
end;
$$;

revoke all on function public.erase_member(uuid) from public, anon, authenticated;
grant execute on function public.erase_member(uuid) to service_role;

-- A cursor page is strictly before its cursor. The pool functions first
-- shipped with an inclusive boundary, so every older page repeated the
-- post the member had just reached.

create or replace function public.for_you_pool(max_age interval default '14 days', lim int default 200, p_before timestamptz default null)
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
    and (p_before is null or p.published_at < p_before)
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
    and (p_before is null or p.published_at < p_before)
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

commit;
