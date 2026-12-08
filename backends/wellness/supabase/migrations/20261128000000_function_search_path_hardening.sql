-- Pin search_path on functions Supabase's security advisor flagged.
-- A fixed public path keeps role-level search_path changes from altering
-- what these functions resolve, without changing their signatures or grants.

alter function public.guard_cloud_routes() set search_path = public;
alter function public.portal_knowledge_clear_stale_embedding() set search_path = public;
