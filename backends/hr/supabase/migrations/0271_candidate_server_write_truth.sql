-- Careers' chat and agent audit rows are server verdicts, not client-owned
-- documents. Their table comments already said writes go through the edge
-- functions, but `for all` owner policies still let a modified client insert
-- assistant turns or rewrite discovered-job presentation/context. Clients
-- keep owner reads; service-role edge functions bypass RLS for writes.
begin;

drop policy if exists "Users manage their own candidate_chat_messages"
  on public.candidate_chat_messages;
create policy "Users read their own candidate_chat_messages"
  on public.candidate_chat_messages for select to authenticated
  using ((select auth.uid()) = user_id);

drop policy if exists "Users manage their own candidate_chat_threads"
  on public.candidate_chat_threads;
create policy "Users read their own candidate_chat_threads"
  on public.candidate_chat_threads for select to authenticated
  using ((select auth.uid()) = user_id);

drop policy if exists "Candidates update their own discovered jobs"
  on public.candidate_discovered_jobs;

commit;
