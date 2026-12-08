-- Schedule the memory vault's daily sweep (dutiva-platform
-- docs/specs/memory-record.md). 20261120000000 shipped
-- portal_memory_housekeeping() unscheduled — its own comment: "Daily:
-- lapsed memories and stale drafts become tombstones. Schedule with
-- pg_cron or the existing nightly job; run as the owner."
--
-- What it does, every day: a live row whose expires_at has lapsed, or an
-- unconfirmed draft older than 30 days, becomes a tombstone — deleted_at
-- set by the sweep, and the table's own update trigger then strips the
-- content (text, kind, provenance, consent, expiry), as the spec's
-- tombstone shape requires. Owner, source and scope stay, so the delete
-- still reaches the member's other devices.
--
-- The function is security definer and the job runs as its owner, so the
-- schedule is a bare select — no edge function, no vault key, nothing to
-- send (unlike portal-notify's and community-moderate's http_post jobs).
--
-- 04:23 UTC, clear of the two live jobs ('*/15 * * * *', '7,37 * * * *').

select cron.schedule(
  'portal-memory-housekeeping',
  '23 4 * * *',
  $$select public.portal_memory_housekeeping()$$
)
where not exists (
  select 1 from cron.job where jobname = 'portal-memory-housekeeping'
);
