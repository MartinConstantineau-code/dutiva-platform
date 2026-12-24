-- 0066 — internal-tier calls and ideas use the current confirmed server
-- identity, not only the bearer token's email claim. Migration 0010 already
-- made the internal self-grant wait for confirmation; this closes the
-- remaining tailored-call predicate gap for an invited holder whose account
-- merely has an unconfirmed internal-domain address, and for a stale token
-- after the server identity's address changes. Admin grants remain the
-- deliberate operator exception.

create or replace function public.invest_is_internal()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.invest_access
    where user_id = (select auth.uid()) and role = 'admin'
  ) or exists (
    select 1 from auth.users
    where id = (select auth.uid())
      and email_confirmed_at is not null
      and lower(email) like '%@dutiva.ca'
  )
$$;

comment on function public.invest_is_internal() is
  'ADR-0036 internal tier: admin grant, or current auth identity with a confirmed @dutiva.ca address. Never a stale bearer email claim alone.';
