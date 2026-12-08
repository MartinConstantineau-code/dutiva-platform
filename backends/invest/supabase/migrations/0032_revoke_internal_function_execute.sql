-- 0032: internal trigger/event functions are not RPCs.
-- They remain owned by postgres and fire from triggers exactly as before, but
-- anonymous and signed-in callers cannot invoke them directly through PostgREST.

revoke execute on function public.invest_check_answer_audit() from anon, authenticated;
revoke execute on function public.invest_grant_internal_access() from anon, authenticated;
revoke execute on function public.invest_guard_parent() from anon, authenticated;
revoke execute on function public.invest_memories_mirror_delete() from anon, authenticated;
revoke execute on function public.invest_memories_mirror_insert() from anon, authenticated;
revoke execute on function public.invest_thesis_audit() from anon, authenticated;
-- rls_auto_enable exists on the live project but is absent from the replayable
-- migration chain (historical drift), so this revocation is conditional.
do $$
begin
  if exists (
    select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname = 'rls_auto_enable' and pg_get_function_identity_arguments(p.oid) = ''
  ) then
    execute 'revoke execute on function public.rls_auto_enable() from anon, authenticated';
  end if;
end $$;
