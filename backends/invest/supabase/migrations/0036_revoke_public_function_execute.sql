-- 0036: finish what 0032 and 0033 meant to do. They revoked EXECUTE from
-- anon and authenticated, but Postgres grants EXECUTE on every new function
-- to PUBLIC, so both roles kept it through PUBLIC. Revoke PUBLIC as well.
--
-- Trigger functions fire exactly as before: Postgres checks EXECUTE when a
-- trigger is created, not when it fires, and a trigger function can't be
-- called as an RPC anyway. The memory RPCs stay callable by signed-in holders;
-- the service role keeps the grant it already has of its own.
--
-- invest_has_access() keeps its PUBLIC grant on purpose. RLS policies for the
-- public role call it, so a signed-out request has to be able to run it and
-- get no rows (section 4 of supabase/tests/rls_enumeration.sql) rather than
-- an error. It only answers for the caller.

revoke execute on function public.invest_check_answer_audit() from public;
revoke execute on function public.invest_grant_internal_access() from public;
revoke execute on function public.invest_guard_parent() from public;
revoke execute on function public.invest_memories_mirror_delete() from public;
revoke execute on function public.invest_memories_mirror_insert() from public;
revoke execute on function public.invest_thesis_audit() from public;
do $$
begin
  if exists (
    select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = 'rls_auto_enable' and pg_get_function_identity_arguments(p.oid) = ''
  ) then
    execute 'revoke execute on function public.rls_auto_enable() from public';
  end if;
end $$;

revoke execute on function public.invest_memory_confirm(uuid) from public, anon;
revoke execute on function public.invest_memory_revoke_all() from public, anon;
revoke execute on function public.invest_memory_set_consent(uuid, boolean) from public, anon;
grant execute on function public.invest_memory_confirm(uuid) to authenticated;
grant execute on function public.invest_memory_revoke_all() to authenticated;
grant execute on function public.invest_memory_set_consent(uuid, boolean) to authenticated;
