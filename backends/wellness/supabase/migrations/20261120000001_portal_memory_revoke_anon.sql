-- The memory vault's member functions are for signed-in members only.
-- 20261120000000 granted them to authenticated but left Postgres's default
-- EXECUTE for PUBLIC, so anon could call them too. Inert (auth.uid() is
-- null, so each raises memory_not_found), but the advisor flags it; this
-- matches portal_memory_housekeeping, which PUBLIC and anon never had.

revoke all on function public.portal_memory_confirm(uuid) from public, anon;
revoke all on function public.portal_memory_set_consent(uuid, boolean) from public, anon;
revoke all on function public.portal_memory_revoke_all() from public, anon;

grant execute on function public.portal_memory_confirm(uuid) to authenticated, service_role;
grant execute on function public.portal_memory_set_consent(uuid, boolean) to authenticated, service_role;
grant execute on function public.portal_memory_revoke_all() to authenticated, service_role;

-- What Mira may read: mira-chat reads the context view with the service
-- role (it filters by the member's id itself). Said outright rather than
-- left to default privileges; anon never reads it.
revoke all on public.portal_memory_context from public, anon;
grant select on public.portal_memory_context to authenticated, service_role;
