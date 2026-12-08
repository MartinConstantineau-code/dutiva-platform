-- Portal: domain invites — a whole email domain can be allowed alongside
-- per-email invites, without opening sign-up to the public.
-- Design notes:
-- * portal_invite_domains mirrors portal_invites' posture: staff-managed
--   (service role / SQL only), never writable by members. Unlike the email
--   list it is SELECTable by any signed-in user — a domain allowlist is not
--   sensitive the way a list of invited addresses is, and the members-insert
--   policy must be able to read it under the caller's RLS anyway.
-- * The @-anchored LIKE keeps 'dutiva.ca' from matching 'evil-dutiva.ca'
--   or 'sub.dutiva.ca' — exact domain only.

create table if not exists public.portal_invite_domains (
  domain text primary key check (domain = lower(domain) and domain <> ''),
  note text,
  created_at timestamptz not null default now()
);
alter table public.portal_invite_domains enable row level security;

create policy portal_invite_domains_select
  on public.portal_invite_domains
  for select
  to authenticated
  using (true);

insert into public.portal_invite_domains (domain, note) values
  ('dutiva.ca', 'Staff domain — internal access');

comment on table public.portal_invite_domains is
  'Domain allowlist for portal access — any address on a listed domain may self-provision a member row, alongside per-email portal_invites.';

drop policy portal_members_insert_invited on public.portal_members;

create policy portal_members_insert_invited
  on public.portal_members
  for insert
  to authenticated
  with check (
    user_id = auth.uid()
    and (
      exists (
        select 1 from public.portal_invites i
        where lower(i.email) = lower(auth.jwt() ->> 'email')
      )
      or exists (
        select 1 from public.portal_invite_domains d
        where lower(auth.jwt() ->> 'email') like '%@' || d.domain
      )
    )
  );
