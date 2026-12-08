-- 0034: schedule the memory vault's daily sweep. 0030 shipped
-- invest_memory_housekeeping() unscheduled; the memory spec requires
-- lapsed memories and stale drafts to become content-free tombstones.
-- The job is a bare owner-side select: no edge function, no vault key and
-- nothing leaves the project. 04:24 UTC is clear of the market sweep's
-- 07:45 UTC schedule.

select cron.schedule(
  'invest-memory-housekeeping',
  '24 4 * * *',
  $$select public.invest_memory_housekeeping()$$
)
where not exists (
  select 1 from cron.job where jobname = 'invest-memory-housekeeping'
);
