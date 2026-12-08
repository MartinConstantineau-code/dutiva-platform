-- Community member-write columns get auth.uid() defaults, same as the
-- portal_* tables in 20261023000003. Client inserts intentionally omit
-- the member column (the RLS with-check still enforces identity);
-- without the default joinSpace and reportPost violated NOT NULL.

alter table public.community_space_members alter column member_id set default auth.uid();
alter table public.community_reports alter column reporter_id set default auth.uid();
