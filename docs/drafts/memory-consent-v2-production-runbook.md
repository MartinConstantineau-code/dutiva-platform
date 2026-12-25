# Memory consent-v2 production migration runbook

**Status:** ready for the founder's authorization decision. Applying this to
production is one of the reserved founder actions — it has never been run
against production or real member data. Every step below is rehearsed
against disposable PostgreSQL by
`backends/wellness/supabase/tests/memory_consent_cutover_rehearsal.py`,
which replays the exact staging: 83 pre-v2 migrations, real legacy-surface
rows, then the consent-v2 migration and the 31 later ones, then the
verification SQL below.

## What the migration is

`20261207000000_portal_memory_consent_v2.sql` moves positive memory consent
to operation-identified, epoch- and revision-checked RPCs; legacy
unversioned positive paths fail closed while legacy withdrawals remain
(they only reduce access). It adds `consent_revision`, the monotonic
`change_seq` column and its backfill, the consent-epoch table with keyed
receipt salts, the operation receipts table, and the version-aware
state/apply/changes functions.

## Pre-agreed data decisions (already settled, restated for the operator)

- **Pre-v2 rows keep their positive consent** (founder-approved): rows that
  were already in Mira's context before the consent model stay consented;
  they gain unique change sequences. Verified exact in
  `memory_consent_cutover_verify.sql`.
- **No member data is rewritten semantically**: the backfill only assigns
  sequence numbers. The migration is written to avoid a volatile-default
  table rewrite (column added first, backfill second, default third), but
  the backfill still updates every memory row — see timing below.

## Before the window

1. Confirm the rehearsal passes on the exact commit being deployed:
   `bash tool/backend_checks_local.sh wellness-postgrest` (includes the
   rehearsal) — never run production steps from an unverified tree.
2. Take a fresh point-in-time recovery position: confirm Supabase PITR /
   nightly backup coverage for the Wellness project and record the
   pre-migration timestamp. This runbook's rollback is restore-based; the
   migration has no reverse SQL because consent state is not downgradable
   without re-opening the unversioned positive paths.
3. Estimate the backfill: `select count(*) from public.portal_memory_items;`
   — the `update … set change_seq = nextval(…)` touches every row once.
   At personal-scale row counts this is seconds; if the count is large,
   schedule a low-traffic window. The statement holds a row-locking update,
   not an AccessExclusive table rewrite.
4. Announce nothing to members: behavior change is invisible to them
   (clients already speak the v2 RPCs or fall back to withdrawal-only
   legacy paths, which keep working for withdrawals).

## Apply

1. Apply the migration chain through the normal reviewed path exactly as
   the staged chain orders it — the consent-v2 migration must land with or
   before the later conditional-write migrations that depend on it; never
   apply it in isolation from the chain order.
2. Apply in one session, `ON_ERROR_STOP` behavior; do not retry a half
   applied migration by hand — restore instead (the chain is
   transaction-wrapped per the migration-runner contract gates).

## Verify — immediately after, before opening traffic

Run the exact assertions of
`backends/wellness/supabase/tests/memory_consent_cutover_verify.sql`
against production-shaped data (the fixture ids are synthetic; adapt only
the ids to real pre-v2 rows chosen read-only beforehand, or run the file
as-is against a throwaway fixture account created for the purpose and
erased after):

1. Pre-v2 rows keep confirmed positive consent and carry unique sequences.
2. They remain retrieval-eligible in `portal_memory_context`.
3. `portal_memory_v2_state` reports them at revision 0 with consent true.
4. `portal_memory_v2_apply` with a wrong revision answers `stale` — the
   fail-closed path is live.
5. A correct epoch/revision grant answers `ok` and writes exactly one
   receipt row.

Any failure: stop, do not open traffic, restore from the pre-migration
position.

## Aftercare

- Watch the first real client sync cycles: `portal_memory_v2_changes` is
  the version-aware pull; the legacy `(updated_at, id)` feed remains for
  old readers during cutover — monitor for error spikes rather than
  assuming them.
- The mirror trigger on `portal_mira_memories` stays until the web app and
  `mira-chat` fully read/write `portal_memory_items`; retiring it is a
  separate reviewed migration, not part of this runbook.
- Record the verification output in the validation corpus as the
  production-cutover evidence note.

## Rollback

Restore to the pre-migration PITR position. There is no forward fix or
reverse migration: consent v2 closes positive legacy paths by design, and
un-applying it would reopen them. Members' withdrawals remain safe in
either direction because they only reduce access.
