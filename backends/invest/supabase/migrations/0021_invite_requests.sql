-- 0021_invite_requests — people asking for an invite from the public page
-- (docs/EXPERIENCE.md D32). Access stays invite-only: a request grants
-- nothing, and the owner still invites from the dashboard.
--
-- Visitors never touch this table. The invest-invite edge function writes
-- it with the service role, so it can limit by source; the admin role reads
-- and tidies it from the You page. ip_hash exists only for that limit: the
-- function salts it per day. The daily sweep clears it within a day and
-- deletes a request after 12 months.

begin;

create table if not exists public.invest_invite_requests (
  id uuid primary key default gen_random_uuid(),
  email text not null unique check (email = lower(email)),
  lang text not null default 'en' check (lang in ('en', 'fr')),
  note text,
  status text not null default 'new' check (status in ('new', 'invited', 'declined')),
  ip_hash text,
  created_at timestamptz not null default now()
);

create index if not exists invest_invite_requests_ip
  on public.invest_invite_requests (ip_hash, created_at desc);
create index if not exists invest_invite_requests_created
  on public.invest_invite_requests (created_at desc);

alter table public.invest_invite_requests enable row level security;

revoke all on public.invest_invite_requests from anon, authenticated;
grant select (id, email, lang, note, status, created_at),
      update (status),
      delete
  on public.invest_invite_requests to authenticated;

drop policy if exists invest_invite_requests_admin on public.invest_invite_requests;
create policy invest_invite_requests_admin on public.invest_invite_requests
  for all
  using (exists (
    select 1 from public.invest_access a
    where a.user_id = auth.uid() and a.role = 'admin'
  ))
  with check (exists (
    select 1 from public.invest_access a
    where a.user_id = auth.uid() and a.role = 'admin'
  ));

commit;
