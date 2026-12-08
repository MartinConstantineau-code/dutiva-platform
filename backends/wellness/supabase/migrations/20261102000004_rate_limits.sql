-- Per-member rate limits for the expensive functions.
--
-- Mira (up to three 4 MB images and a 90s model call per turn), voice
-- (STT/TTS) and the embedding backfill all land on one self-hosted GPU
-- box — and, with cloud consent, on a metered provider. Only
-- community-submit had a limit; one looping client could starve
-- everyone else. rate_take() is a fixed-window counter: atomic per
-- (member, bucket) via an advisory lock, service-role only, and it
-- prunes the member's day-old events as it goes so the table stays
-- small. Erasure cascades from auth.users.

create table if not exists public.portal_rate_events (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users (id) on delete cascade,
  bucket text not null,
  created_at timestamptz not null default now()
);
create index if not exists portal_rate_events_lookup
  on public.portal_rate_events (user_id, bucket, created_at desc);
alter table public.portal_rate_events enable row level security;
-- No policies: members never read or write this table directly.

create or replace function public.rate_take(uid uuid, bucket text, max_n int, window_s int)
returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  used int;
begin
  perform pg_advisory_xact_lock(hashtext(uid::text || ':' || bucket));
  select count(*) into used from public.portal_rate_events e
    where e.user_id = uid and e.bucket = rate_take.bucket
      and e.created_at > now() - make_interval(secs => window_s);
  if used >= max_n then
    return false;
  end if;
  insert into public.portal_rate_events (user_id, bucket) values (uid, rate_take.bucket);
  delete from public.portal_rate_events e
    where e.user_id = uid and e.created_at < now() - interval '1 day';
  return true;
end;
$$;

revoke all on function public.rate_take(uuid, text, int, int) from public, anon, authenticated;
grant execute on function public.rate_take(uuid, text, int, int) to service_role;
