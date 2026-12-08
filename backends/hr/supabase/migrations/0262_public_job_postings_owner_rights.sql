-- 0262: the public job board view runs with its owner's rights again.
--
-- 0255 made public_job_postings run as the caller. Applied to production on
-- 2026-12-01, that broke the board both ways it is read:
--   - signed out: anon is now checked against every policy on
--     hr_job_postings, including the members' ones that call is_org_admin,
--     which anon may not execute ("permission denied for function
--     is_org_admin");
--   - signed in as a candidate: no policy lets a non-member read another
--     organization's postings or name, so the board comes back empty.
-- Opening hr_job_postings to every signed-in user would expose columns the
-- board deliberately leaves out (work_sample_scenario and the rest). The
-- view's own column list and its status = 'active' filter are the boundary,
-- so it keeps owner rights; Supabase's security_definer_view lint on it is
-- expected. 0255's column-scoped organizations grant to anon stays: it only
-- reaches the id and name of organizations with an active posting.

alter view public.public_job_postings set (security_invoker = false);
