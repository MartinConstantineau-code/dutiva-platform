-- Private notes — member-to-member 1:1, consent-gated and screened.
-- Spec: docs/wiki/Unified-Home.md §D. A handle can send a note
-- *request* (screened like a post: rules + inline judge; held requests
-- are invisible to the recipient — fail-closed). Accepting opens a
-- canonical thread (member_a < member_b, one per pair). Messages
-- deliver on rules-pass and are judged async by community-moderate —
-- publish-then-scan, like established members' posts. Blocks and
-- reports are member-visible surfaces with the same quiet semantics.
--
-- Identity model unchanged: sender_handle / handle_text snapshots only;
-- nothing here joins back to portal_members beyond opaque auth uids.

create table public.community_note_threads (
  id uuid primary key default gen_random_uuid(),
  member_a uuid not null references auth.users (id) on delete cascade,
  member_b uuid not null references auth.users (id) on delete cascade,
  handle_a text not null,
  handle_b text not null,
  created_at timestamptz not null default now(),
  check (member_a < member_b),
  unique (member_a, member_b)
);

create table public.community_note_requests (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references auth.users (id) on delete cascade,
  recipient_id uuid not null references auth.users (id) on delete cascade,
  sender_handle text not null,
  body text not null,
  lang text not null default 'en' check (lang in ('en', 'fr')),
  -- held = screened, invisible to recipient until resolved
  status text not null default 'held'
    check (status in ('held', 'pending', 'accepted', 'declined', 'expired', 'rejected')),
  status_reason text,
  thread_id uuid references public.community_note_threads (id) on delete set null,
  content_hash text not null,
  policy_version int not null default 1,
  category text,
  severity text,
  confidence numeric,
  created_at timestamptz not null default now(),
  resolved_at timestamptz,
  resolved_by text,
  check (sender_id <> recipient_id)
);
create index cnr_recipient on public.community_note_requests (recipient_id, status);
create index cnr_sender on public.community_note_requests (sender_id, status);

create table public.community_note_messages (
  id uuid primary key default gen_random_uuid(),
  thread_id uuid not null references public.community_note_threads (id) on delete cascade,
  author_id uuid not null references auth.users (id) on delete cascade,
  handle_text text not null,
  body text not null,
  lang text not null default 'en' check (lang in ('en', 'fr')),
  status text not null default 'published'
    check (status in ('published', 'held', 'removed', 'hidden', 'expired', 'rejected')),
  status_reason text,
  report_count int not null default 0,
  category text,
  severity text,
  confidence numeric,
  policy_version int not null default 1,
  -- async judge pass: null until community-moderate has looked
  judged_at timestamptz,
  created_at timestamptz not null default now(),
  resolved_at timestamptz,
  resolved_by text
);
create index cnm_thread on public.community_note_messages (thread_id, created_at);
create index cnm_unjudged on public.community_note_messages (judged_at)
  where status = 'published' and judged_at is null;

create table public.community_note_blocks (
  blocker_id uuid not null references auth.users (id) on delete cascade,
  blocked_id uuid not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  check (blocker_id <> blocked_id)
);

create table public.community_note_reports (
  id uuid primary key default gen_random_uuid(),
  message_id uuid not null references public.community_note_messages (id) on delete cascade,
  reporter_id uuid not null references auth.users (id) on delete cascade default auth.uid(),
  reason text not null check (reason in ('harm', 'abuse', 'privacy', 'spam', 'other')),
  note text,
  created_at timestamptz not null default now(),
  unique (message_id, reporter_id)
);

alter table public.community_note_threads enable row level security;
alter table public.community_note_requests enable row level security;
alter table public.community_note_messages enable row level security;
alter table public.community_note_blocks enable row level security;
alter table public.community_note_reports enable row level security;

-- Threads: participants + staff only.
create policy cnt_select on public.community_note_threads for select to authenticated
  using (member_a = auth.uid() or member_b = auth.uid() or public.is_staff());

-- Requests: sender sees their own any status; recipient only sees
-- deliverable rows — held/rejected/expired never reached them and stay
-- invisible. No member writes: the submit function owns the machine.
create policy cnr_select on public.community_note_requests for select to authenticated
  using (
    public.is_staff()
    or sender_id = auth.uid()
    or (recipient_id = auth.uid() and status in ('pending', 'accepted', 'declined'))
  );

-- Messages: participants see published + their own suppressed rows;
-- staff sees everything (a report already pulls context anyway).
create policy cnm_select on public.community_note_messages for select to authenticated
  using (
    public.is_staff()
    or (
      exists (
        select 1 from public.community_note_threads t
        where t.id = thread_id and (t.member_a = auth.uid() or t.member_b = auth.uid())
      )
      and (status = 'published' or author_id = auth.uid())
    )
  );

-- Blocks: the blocker owns their rows — quiet, never announced.
create policy cnb_select on public.community_note_blocks for select to authenticated
  using (blocker_id = auth.uid() or public.is_staff());
create policy cnb_insert on public.community_note_blocks for insert to authenticated
  with check (blocker_id = auth.uid());
create policy cnb_delete on public.community_note_blocks for delete to authenticated
  using (blocker_id = auth.uid());

-- Reports: the reporter files + reads their own; participants only.
create policy cnrep_insert on public.community_note_reports for insert to authenticated
  with check (
    reporter_id = auth.uid()
    and exists (
      select 1 from public.community_note_messages m
        join public.community_note_threads t on t.id = m.thread_id
      where m.id = message_id
        and m.status = 'published'
        and (t.member_a = auth.uid() or t.member_b = auth.uid())
    )
  );
create policy cnrep_select on public.community_note_reports for select to authenticated
  using (reporter_id = auth.uid() or public.is_staff());

-- The queue/events ledger carries note subjects too.
alter table public.moderation_queue
  drop constraint moderation_queue_subject_type_check;
alter table public.moderation_queue
  add constraint moderation_queue_subject_type_check
  check (subject_type in ('post', 'handle', 'note_request', 'note_message'));

alter table public.moderation_events
  drop constraint moderation_events_subject_type_check;
alter table public.moderation_events
  add constraint moderation_events_subject_type_check
  check (subject_type in ('post', 'handle', 'note_request', 'note_message'));

-- Report trigger — mirrors on_community_report: count, event row,
-- hide at threshold, queue either way.
create or replace function public.on_note_report() returns trigger
language plpgsql security definer set search_path = pg_catalog, public
as $$
declare
  v_count int;
  v_threshold int;
begin
  update public.community_note_messages
     set report_count = report_count + 1
   where id = new.message_id
  returning report_count into v_count;

  select coalesce(
    (select (thresholds ->> 'reportHideThreshold')::int
       from public.moderation_policies where active limit 1),
    2
  ) into v_threshold;

  insert into public.moderation_events
    (subject_type, subject_id, stage, actor, action, rationale)
  values
    ('note_message', new.message_id, 'report', 'member', 'note', new.reason);

  if v_count >= v_threshold then
    update public.community_note_messages
       set status = 'hidden', resolved_by = 'reports', resolved_at = now()
     where id = new.message_id and status = 'published';
    insert into public.moderation_queue (subject_type, subject_id, kind, severity)
    values ('note_message', new.message_id, 'report', 's2')
    on conflict do nothing;
  else
    insert into public.moderation_queue (subject_type, subject_id, kind, severity)
    values ('note_message', new.message_id, 'report', 's3')
    on conflict do nothing;
  end if;
  return new;
end;
$$;

create trigger community_note_reports_after_insert
  after insert on public.community_note_reports
  for each row execute function public.on_note_report();
