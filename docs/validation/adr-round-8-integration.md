# Round 8 — consolidate reviews and validate transactional consent

Baseline: round 7 head a8620e53798f4c999465e1a8a6eb21839a412a7b.
No production database, provider, settings, user data or application
submission accessed or changed. No main branch update.

## Consolidated review sequence

GitLab comparisons verified that the round 4 branch contains rounds
3–4 (10 commits and 16 changed files versus main), and round 7
contains rounds 5–7 on top of that branch (8 commits and 17 changed
files before this round). No deletions or renames were returned.

- [Platform !131](https://gitlab.com/martin.constantineau/dutiva-platform/-/merge_requests/131):
  retargeted to main, rounds 3–4 architecture/doc/CI changes.
- [Platform !134](https://gitlab.com/martin.constantineau/dutiva-platform/-/merge_requests/134):
  retargeted to the round 4 branch, rounds 5–8 corrective code and tests.
  Keep draft; after !131 merges, retarget to main and revalidate.
- !130, !132 and !133 closed as superseded after adding explanatory
  notes; their source branches, commits and review history retained.
- [Invest !16](https://gitlab.com/dutiva-canada/invest/-/merge_requests/16)
  and [HR !10](https://gitlab.com/dutiva-canada/hr/-/merge_requests/10)
  remain separate draft product corrections; do not merge on the
  basis of pipeline summary alone.

The new !131 pipeline 3165447796 failed required browser-vault on
ci_quota_exceeded; optional voice-local/voice-tuning also failed.
Invest pipeline 3165293631 failed required test:rls and check on quota.
HR pipeline 3165426859 reports success but both listed security jobs
failed on quota with allow_failure. !134's post-retarget pipeline
3165447983 had only failed optional voice jobs returned in its job
listing; this is not proof of Rust, docs, or other required checks.
No CI requirement has been removed, waived or bypassed.

## Production-code candidate: remaining local memory mutations

Round 7 made confirmation, consent changes and local revoke-all
transactional. Round 8 extends the same invariant in
core/dutiva-core/src/memory.rs to member-entered creation, kept model
proposals (including provenance), edits, review-date changes and
storage-scope moves in both directions. The move to device-only uses
the existing tombstone/delete logic within the same transaction;
a private helper prevents opening a second transaction. The existing
delete path already used a transaction. No binding signatures, sync
wire protocol, product policy or eligibility defaults changed.

Three added Rust regression functions inject outbox failures and check:
new and model-proposed memories are not left behind; text/review edits
roll back; a failed device-only move leaves no duplicate, and a failed
move back to synced leaves the local-only scope intact. The round 7
tests remain. All product Rust tests are unexecuted. Review transaction
ownership at actual call sites, run formatting/clippy, default and
product-feature tests and both binding surfaces before merge.

## Executed consent contract fixtures

- Round 7 Node model: rerun, 12/12 passed. File SHA-256
  06fd600237c44a591a86ac3fa3f4c446e6d56fb1bc45f6b683dc0dd037b8c0f0.
- New [SQLite transactional fixture](../../tool/round8-prototypes/consent_sqlite_test.py):
  Python standard library, SQLite 3.46.1, 10/10 passed. File SHA-256
  f714b537ae643bd6f01028b85bfd09bab16db1e8df62ac0fb5600b1284e15ab7.
  GitLab content hash verified against the executed file.

Run from the repository root:

```sh
node --test tool/round7-prototypes/consent-contract.test.mjs
python3 tool/round8-prototypes/consent_sqlite_test.py
```

The new file implements an isolated reference transaction with
per-account epoch, per-row revision, operation receipt fingerprint,
current authorization snapshot and atomic mutation/receipt. Tests use
disposable SQLite files and separate connections for concurrent
grants and grant/revoke-all. They cover stale consent-bearing create,
old create replay, stale initial confirmation, explicit false on
closed pattern, altered duplicate payload, withdrawal replay, lost
receipt insertion, final tombstone and other-account isolation.
A historical successful receipt is returned with the current state,
not interpreted as present permission. No real user content stored.

This is not a production SQL migration or a security certification.
SQLite BEGIN IMMEDIATE serializes writers database-wide; PostgreSQL
must instead lock the account/row in consistent order and prove
concurrency on separate sessions. The fixture trusts its synthetic
caller identity and omits auth, real memory fields, retention,
entitlement gates, expiry and client transport. It rejects stale
creates and initial confirms entirely; how to retain content
without consent in those cases requires policy/UX approval.
No production versioned consent protocol has been installed.

## Production cutover inventory (newly verified source)

The following accepted source snapshots from round 4 remain the
basis for planning. The current main migrations were retrieved again
in this round. Inspect actual applied schema, grants, active clients,
legacy routes and service-role writers before cutover.

| Route | Current source | Required migration treatment |
|---|---|---|
| Create with consent | Invest 0030 lines 74–131; Wellness 20261120000000 lines 71–123; platform supabase.rs 1199–1226 | Direct authenticated insert is allowed by owner RLS and the insert trigger can preserve supplied consent. Versioned create must govern this path; reject stale positive grants even when the memory id is new. |
| Confirm | Invest 0030 lines 170–183; Wellness 20261120000000 lines 162–175; supabase.rs 1227–1233 | Existing !16/proposed Wellness fix prevents repeated confirm from restoring consent, not stale initial confirmation. Versioned confirm accepts explicit allow and performs one mutation. |
| Grant/withdraw | Invest 0030 lines 184–194; Wellness lines 176–186; supabase.rs 1234–1240 | Versioned grant validates current epoch/revision; withdrawal remains privacy-preserving and idempotent. No permissive legacy grant RPC after cutover. |
| Account revoke-all | Invest 0030 lines 196–204; Wellness lines 188–196; platform memory.rs local loop | Product-local server epoch advancement and withdrawal of every owned server row, including unseen rows; local offline withdrawal queues a durable operation and does not promise remote completion. |
| Legacy mirror | Invest 0030 lines 266–298; Wellness lines 264–302 | Old table insert triggers mirror new rows with consent. Verify whether still reachable; retire or route through the versioned policy. Disabling the old confirm RPC alone is insufficient. |
| Ordinary patch/delete | Owner-scoped column update grants in both migrations | Patch must not write authorization; delete remains final and must participate in relevant locking. |
| Other paths | Product service-role writers, imports and erasure; account.rs journey gate restore | Audit every positive authorization writer; distinguish user-entered, imported, proposed and locally held data. Erasure must remove associated receipt/epoch data per reviewed retention policy. |

### Proposed v2 interface and implementation sequence (not accepted)

1. Establish product-local account epoch and memory revision, and an
   operation receipt keyed by authenticated owner + operation id. Use
   one canonical validated payload digest, including exact consent
   intent and identity. No cross-product id.
2. Introduce authenticated RPCs (or one validated typed RPC) for
   version-aware create/confirm/grant/withdraw/revoke-all. Positive
   operations require current version; stale requests never auto-retry
   with a refreshed version. Return both operation result and current
   version/authorization, not just a historical acknowledgement.
3. Extend pull responses and the durable core outbox. A grant is
   pending until acknowledged; a withdrawal suppresses local context
   immediately when persisted. Resolve legacy queued creates/confirm
   and grants in a reviewed compatibility migration. Device-only
   records remain local. Keep binding/UI status and localized copy
   honest about pending remote revocation.
4. Migrate both backends and clients in a disposable test environment.
   Test role grants, RLS, direct inserts/legacy mirror/service writers,
   simultaneous grants and revocations, offline creates, lost responses,
   pattern closure/reopen, tombstones, expiry and account erasure.
5. Cutover must remove or constrain every legacy positive-grant path.
   Do not leave a version-unaware alternate route or permissive
   rollback. Decide stale-content treatment, receipt retention, and
   old-client read/withdraw-only behavior before activation.

The existing accepted policy on confirmation and pattern reopening
requires explicit reconciliation with this proposed version rule.
No production migration was authored for the full protocol in this
round: changing one server without the client and legacy-path cutover
would leave bypasses and create incompatible releases.

## Release sequence and ownership

1. Obtain actual local runner or CI capacity; run !131's documentation
   checks and required browser-vault regression. Review and merge
   documentation if green. Retarget !134 to main, inspect combined diff.
2. Run Invest !16's required checks on a disposable PostgreSQL DB.
   Obtain Wellness maintainer access and apply the matching reviewed
   change in that repository, not the platform. Confirm both tests.
3. Run HR !10 SQL, two-session concurrency, edge and fake-ATS tests,
   regenerate types, review conservative capacity accounting and
   stuck-claim reconciliation before activating autonomous sends.
4. Execute platform formatting, Rust/Dart/product-feature gates and
   the browser test in an authorized environment. The prior Chromium
   restriction remains; native own-redirect and organization cache
   corrections are not certified.
5. Approve and implement the coordinated versioned-consent contract,
   server organization revocation and trusted speech authorization.
   The latter two require product-bound action provenance and
   server-owned consent/safety respectively; do not bypass with
   UI checks or activate June server synthesis.

No new MR stack was created. Local Rust, PostgreSQL, Deno and Dart
binaries are still unavailable. Wellness connector permissions still
show no project/group access. Product code corrections remain drafts;
the executed tests above verify reference models only.
