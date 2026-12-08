-- 0254: pin search_path on functions Supabase's security advisor flagged.
-- A fixed public path keeps role-level search_path changes from altering
-- what these functions resolve, without changing their signatures or grants.

alter function public.claim_candidate_ai_call(uuid) set search_path = public;
alter function public.comms_contact_segment_memberships_set_updated_at() set search_path = public;
alter function public.comms_contact_segments_set_updated_at() set search_path = public;
alter function public.finance_categorization_feedback_set_updated_at() set search_path = public;
alter function public.finance_category_rules_set_updated_at() set search_path = public;
alter function public.finance_import_sessions_set_updated_at() set search_path = public;
alter function public.finance_workspace_settings_set_updated_at() set search_path = public;
alter function public.guard_candidate_application_update() set search_path = public;
alter function public.job_posting_set_slug() set search_path = public;
alter function public.job_posting_slug(text, uuid) set search_path = public;
alter function public.match_advisor_guidance(text, integer) set search_path = public;
alter function public.update_candidate_updated_at() set search_path = public;
alter function public.update_updated_at_column() set search_path = public;
