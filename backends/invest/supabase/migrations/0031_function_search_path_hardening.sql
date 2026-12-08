-- 0031: pin search_path on functions Supabase's security advisor flagged.
-- A fixed public path keeps role-level search_path changes from altering
-- what these functions resolve, without changing their signatures or grants.

alter function public.invest_charter_guard() set search_path = public;
alter function public.invest_charter_keep() set search_path = public;
alter function public.invest_guard_account() set search_path = public;
alter function public.invest_guard_order() set search_path = public;
alter function public.invest_guard_signal() set search_path = public;
alter function public.invest_guard_suggestion() set search_path = public;
alter function public.invest_guard_verdict() set search_path = public;
alter function public.invest_is_client() set search_path = public;
alter function public.invest_thread_touch() set search_path = public;
