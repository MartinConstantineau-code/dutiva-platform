-- Portal P0: invites + member rows.
-- Design notes:
-- * portal_invites has exactly one policy: a signed-in user may check
--   whether THEIR OWN email is invited. The list is never readable.
-- * portal_members insert is gated on the invite (own row + invited email),
--   so an uninvited sign-in can never create a member row — which is also
--   what every future content table will key its RLS on.

create table if not exists public.portal_invites (
  email text primary key,
  note text,
  created_at timestamptz not null default now()
);
alter table public.portal_invites enable row level security;

create policy portal_invites_select_own
  on public.portal_invites
  for select
  to authenticated
  using (lower(email) = lower(auth.jwt() ->> 'email'));

create table if not exists public.portal_members (
  user_id uuid primary key references auth.users (id) on delete cascade,
  display_name text,
  locale text not null default 'en' check (locale in ('en', 'fr')),
  created_at timestamptz not null default now()
);
alter table public.portal_members enable row level security;

create policy portal_members_select_own
  on public.portal_members
  for select
  to authenticated
  using (user_id = auth.uid());

create policy portal_members_update_own
  on public.portal_members
  for update
  to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

create policy portal_members_insert_invited
  on public.portal_members
  for insert
  to authenticated
  with check (
    user_id = auth.uid()
    and exists (
      select 1 from public.portal_invites i
      where lower(i.email) = lower(auth.jwt() ->> 'email')
    )
  );

comment on table public.portal_invites is
  'Invite list for early access. Staff inserts rows via SQL/service role; members can only confirm their own email is listed.';
comment on table public.portal_members is
  'One row per portal member, created on first sign-in when the email is invited. All member content tables RLS on user_id.';
