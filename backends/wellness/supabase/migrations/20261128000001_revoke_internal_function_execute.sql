-- Internal helpers and trigger functions are not RPCs. They remain callable
-- from their owning triggers/functions, but anonymous and signed-in callers
-- cannot invoke them directly through PostgREST.

revoke execute on function public.embedding_dims() from anon, authenticated;
revoke execute on function public.on_community_report() from anon, authenticated;
revoke execute on function public.on_note_report() from anon, authenticated;
revoke execute on function public.portal_knowledge_sync_topic() from anon, authenticated;
revoke execute on function public.portal_mira_memories_mirror() from anon, authenticated;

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
