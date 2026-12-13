-- Make personal account erasure atomic with the GoTrue delete.
--
-- 0267 made the public-schema row changes one transaction, but the edge
-- function still committed that transaction before calling Auth Admin's
-- deleteUser. If the Auth call then failed, the person kept an auth account
-- with no profile or memberships left. The auth delete itself is the only
-- transaction that can cover both outcomes, so this trigger performs the
-- same idempotent row erasure inside it. Storage objects remain external:
-- the edge function removes personal prefixes before deleting the user.
--
-- Rollback:
--   drop trigger if exists personal_account_erasure_rows on auth.users;
--   drop function if exists public.delete_personal_account_rows_trigger();

-- Hosted Supabase reserves the auth schema: triggers may be attached to
-- auth.users, but user-defined functions must live outside it.
create or replace function public.delete_personal_account_rows_trigger()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, auth
as $$
begin
  perform public.delete_personal_account_rows(old.id, old.email);
  return old;
end;
$$;

revoke all on function public.delete_personal_account_rows_trigger()
  from public, anon, authenticated, service_role;

drop trigger if exists personal_account_erasure_rows on auth.users;
create trigger personal_account_erasure_rows
  before delete on auth.users
  for each row execute function public.delete_personal_account_rows_trigger();
