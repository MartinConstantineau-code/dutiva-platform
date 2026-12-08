-- 0009: remove the duplicate SELECT path on sentinel_watch.
--
-- 0002's generated "Members read" policy already covers SELECT. The table's
-- write policy was FOR ALL, so Postgres evaluated two permissive SELECT
-- policies for the same rows (Supabase performance advisor
-- multiple_permissive_policies). Split the write side by command; SELECT
-- stays exactly where it was.

drop policy if exists "Members keep the watch list" on public.sentinel_watch;

create policy "Members add watch items" on public.sentinel_watch
  for insert to authenticated
  with check (public.is_sentinel_member(organization_id));

create policy "Members change watch items" on public.sentinel_watch
  for update to authenticated
  using (public.is_sentinel_member(organization_id))
  with check (public.is_sentinel_member(organization_id));

create policy "Members remove watch items" on public.sentinel_watch
  for delete to authenticated
  using (public.is_sentinel_member(organization_id));
