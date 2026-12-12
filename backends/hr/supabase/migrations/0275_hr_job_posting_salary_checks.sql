-- Job posting salary ranges are money: never negative, never reversed.
-- The native core has always enforced that shape before queueing a write;
-- the database did not, leaving direct REST writes outside the contract the
-- public board reads. NOT VALID is deliberate: existing production rows are
-- not rewritten or scanned by this migration, while every new insert and
-- update is constrained.
--
-- Rollback:
--   alter table public.hr_job_postings
--     drop constraint if exists hr_job_postings_salary_min_nonnegative,
--     drop constraint if exists hr_job_postings_salary_max_nonnegative,
--     drop constraint if exists hr_job_postings_salary_range_ordered;

alter table public.hr_job_postings
  add constraint hr_job_postings_salary_min_nonnegative
    check (salary_min is null or salary_min >= 0) not valid,
  add constraint hr_job_postings_salary_max_nonnegative
    check (salary_max is null or salary_max >= 0) not valid,
  add constraint hr_job_postings_salary_range_ordered
    check (salary_min is null or salary_max is null or salary_max >= salary_min) not valid;
