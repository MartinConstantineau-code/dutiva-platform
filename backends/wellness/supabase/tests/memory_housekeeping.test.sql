-- memory_housekeeping — the daily sweep (20261124000000) over
-- portal_memory_items (20261120000000). Run against the local Supabase
-- (supabase db start / podman), never a live project:
--
--   psql $DB_URL -v ON_ERROR_STOP=1 -f supabase/tests/memory_housekeeping.test.sql
--
-- Same assertion style as memory_items.test.sql; one transaction that
-- rolls back.

set client_min_messages = warning;

create or replace function pg_temp.ok(cond boolean, label text)
returns void language plpgsql as $$
begin
  if not coalesce(cond, false) then
    raise exception 'FAIL: %', label;
  end if;
  raise notice 'ok: %', label;
end $$;

begin;

-- ── fixtures ─────────────────────────────────────────────────────────
-- The trusted (owner) path keeps the created_at we set, so the stale
-- draft really is 40 days old.
insert into auth.users (id, raw_user_meta_data) values
  ('00000000-0000-4000-8000-0000000000d1', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb),
  ('00000000-0000-4000-8000-0000000000d2', '{"adult_declared":true,"adult_declaration_version":"2026-12-10"}'::jsonb);

insert into public.portal_memory_items
  (id, user_id, kind, text, source, provenance, scope, assistant_consent_at, confirmed_at, expires_at, created_at)
values
  -- swept: lapsed
  ('00000000-0000-4000-8000-00000000e001', '00000000-0000-4000-8000-0000000000d1',
   'fact', 'short-lived', 'member_entered', '["checkin"]'::jsonb, 'synced',
   now() - interval '10 days', now() - interval '10 days',
   now() - interval '1 hour', now() - interval '10 days'),
  -- swept: an unconfirmed draft older than 30 days
  ('00000000-0000-4000-8000-00000000e002', '00000000-0000-4000-8000-0000000000d1',
   'goal', 'a draft the member never kept', 'model_proposed', '["chat"]'::jsonb, 'synced',
   null, null, null, now() - interval '40 days'),
  -- kept: a fresh draft, still inside its 30 days
  ('00000000-0000-4000-8000-00000000e003', '00000000-0000-4000-8000-0000000000d1',
   'fact', 'a draft the member may still keep', 'model_proposed', '[]'::jsonb, 'synced',
   null, null, null, now() - interval '1 day'),
  -- kept: confirmed, consented, no expiry
  ('00000000-0000-4000-8000-00000000e004', '00000000-0000-4000-8000-0000000000d1',
   'preference', 'mornings', 'member_entered', '[]'::jsonb, 'synced',
   now() - interval '3 days', now() - interval '3 days', null, now() - interval '3 days'),
  -- kept: expiry still ahead
  ('00000000-0000-4000-8000-00000000e005', '00000000-0000-4000-8000-0000000000d1',
   'event', 'until next month', 'member_entered', '[]'::jsonb, 'synced',
   now(), now(), now() + interval '30 days', now()),
  -- untouched: already a tombstone (inserted live, then tombstoned —
  -- the checks only accept the content-free shape once deleted_at is set)
  ('00000000-0000-4000-8000-00000000e006', '00000000-0000-4000-8000-0000000000d2',
   'fact', 'already gone', 'member_entered', '["journal"]'::jsonb, 'synced',
   now() - interval '60 days', now() - interval '60 days', null, now() - interval '60 days');

update public.portal_memory_items
   set deleted_at = now() - interval '5 days', text = null, kind = null
 where id = '00000000-0000-4000-8000-00000000e006';

-- ── the sweep ────────────────────────────────────────────────────────
select public.portal_memory_housekeeping();

select pg_temp.ok(
  (select deleted_at is not null from public.portal_memory_items
    where id = '00000000-0000-4000-8000-00000000e001'),
  'a lapsed memory becomes a tombstone');
select pg_temp.ok(
  (select deleted_at is not null from public.portal_memory_items
    where id = '00000000-0000-4000-8000-00000000e002'),
  'a draft older than 30 days becomes a tombstone');
select pg_temp.ok(
  (select deleted_at is null from public.portal_memory_items
    where id = '00000000-0000-4000-8000-00000000e003'),
  'a fresh draft survives');
select pg_temp.ok(
  (select deleted_at is null from public.portal_memory_items
    where id = '00000000-0000-4000-8000-00000000e004'),
  'a confirmed, consented memory survives');
select pg_temp.ok(
  (select deleted_at is null from public.portal_memory_items
    where id = '00000000-0000-4000-8000-00000000e005'),
  'a memory whose expiry is still ahead survives');

-- The tombstone is content-free (invariant: "tombstoned, then purged" —
-- the update trigger strips the row): text, kind, provenance, consent
-- and expiry all go; owner, source and scope stay so the delete still
-- reaches the member's other devices.
select pg_temp.ok(
  (select text is null and kind is null and provenance = '[]'::jsonb
      and assistant_consent_at is null and confirmed_at is null
      and review_at is null and expires_at is null
   from public.portal_memory_items where id = '00000000-0000-4000-8000-00000000e001'),
  'the lapsed tombstone carries no content or consent');
select pg_temp.ok(
  (select user_id = '00000000-0000-4000-8000-0000000000d1' and scope = 'synced'
      and source = 'member_entered'
   from public.portal_memory_items where id = '00000000-0000-4000-8000-00000000e001'),
  'the lapsed tombstone keeps owner, scope and source');
select pg_temp.ok(
  (select text is null and provenance = '[]'::jsonb
      and source = 'model_proposed'
   from public.portal_memory_items where id = '00000000-0000-4000-8000-00000000e002'),
  'the stale-draft tombstone is content-free too');

-- An existing tombstone is left exactly as it was.
select pg_temp.ok(
  (select deleted_at = now() - interval '5 days' from public.portal_memory_items
    where id = '00000000-0000-4000-8000-00000000e006'),
  'an old tombstone is untouched');

-- ── the schedule ─────────────────────────────────────────────────────
select pg_temp.ok(
  exists (select 1 from cron.job
    where jobname = 'portal-memory-housekeeping'
      and active
      and schedule = '23 4 * * *'
      and command = 'select public.portal_memory_housekeeping()'),
  'pg_cron runs the sweep daily as its owner');
select pg_temp.ok(
  (select count(*) = 1 from cron.job where jobname = 'portal-memory-housekeeping'),
  'the job is scheduled exactly once (the migration is idempotent)');

rollback;
