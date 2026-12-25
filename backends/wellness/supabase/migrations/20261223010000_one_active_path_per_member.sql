-- One active growth path per member.
--
-- The product rule is one active path at a time, not merely one active
-- enrolment in each path. The original partial unique index included
-- path_id, so two devices (or a stale read followed by a retry) could admit
-- active enrolments in two different paths. The broader partial unique index
-- below is the server-side verdict: simultaneous or direct writes cannot both
-- become active for one member.
--
-- If this index cannot be created on an existing database, duplicate active
-- enrolments already exist there. This migration intentionally does not choose
-- which member progress to keep; that data remediation needs an explicit
-- product decision rather than an automatic deletion.

create unique index if not exists portal_path_enrollments_one_active_per_member
  on public.portal_path_enrollments (user_id)
  where status = 'active';

-- The narrower per-path index is subsumed by the per-member index. Keeping
-- both would make every enrolment write maintain redundant key order.
drop index if exists public.portal_path_enrollments_one_active;
