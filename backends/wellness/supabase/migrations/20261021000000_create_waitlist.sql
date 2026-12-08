-- Waitlist capture for the Dutiva Wellness landing page.
-- Insert-only for the public anon key: visitors can join the list,
-- but nobody can read it back through the API. Reads go through the
-- service role / dashboard.

create table if not exists public.waitlist (
  id uuid primary key default gen_random_uuid(),
  email text not null,
  organization text,
  locale text not null default 'en' check (locale in ('en', 'fr')),
  source text not null default 'landing',
  -- CASL: a row exists only when the express-consent box was checked;
  -- consent + created_at together are the proof trail.
  consent boolean not null default false,
  created_at timestamptz not null default now(),
  constraint waitlist_email_length check (char_length(email) <= 320)
);

-- Case-insensitive uniqueness on email.
create unique index if not exists waitlist_email_lower_key
  on public.waitlist (lower(email));

alter table public.waitlist enable row level security;

-- Public can insert a syntactically plausible email; nothing else.
create policy waitlist_insert_public
  on public.waitlist
  for insert
  to anon, authenticated
  with check (
    char_length(email) <= 320
    and position('@' in email) > 1
    and char_length(coalesce(organization, '')) <= 200
    and consent
  );

comment on table public.waitlist is
  'Landing-page early-access signups. Insert-only via anon key; no select policy is intentional.';
