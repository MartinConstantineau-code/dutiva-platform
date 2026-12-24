# Validation 0174: real Wellness core through PostgREST

Date: 2026-12-21  
Status: implemented; focused live evidence and canonical full gates passed

## Scope

Issue #3 requires Wellness member-row synchronization to be safe across exact
retries, deletes, tombstones, concurrent devices and older clients. Validation
0095/0096 and the server-order migrations established the member-local date and
server admission rules, and `member_row_sync_postgrest.py` already raced the
RPCs directly through disposable PostgreSQL/PostgREST. The remaining
integration risk was that those tests never drove the public Wellness core: a
client serialization, session, vault-reopen or pull/replace defect could exist
while every hand-written server RPC drill still passed.

## Reproduction and root cause

Before this validation, running the Wellness disposable PostgREST harness
exercised `portal_journal_sync_write` and `portal_record_sync_write` only with
hand-written JSON payloads. No executable path signed in with
`WellnessCore`, let its own outbox choose and reuse operation IDs, or deleted
through the public facade after reopening the encrypted local vault. That
missing integration evidence was reproducible from the harness itself: it had
server concurrency assertions but no core probe or public-core round trip.

The root cause was test architecture, not a proven product defect: server RPC
correctness and client outbox correctness had been validated in separate
layers, leaving their composition unproven.

## Implementation

`core/dutiva-core/examples/wellness_row_sync_probe.rs` is validation-only
tooling. Its `write` mode:

1. opens the real public `WellnessCore` facade in the `wellness` feature
   composition;
2. verifies the synthetic sign-in code through the Supabase-shaped loopback
   gateway;
3. writes a private journal page through the public facade;
4. receives no response to the first committed journal RPC because the gateway
   closes the connection after PostgreSQL has committed;
5. requires that sync to surface `Offline`;
6. syncs again through the same core/outbox and requires the exact page to be
   present locally, not pending.

Its `delete` mode reopens the same encrypted local vault, deletes the page
through the public facade, syncs, and requires it to remain absent after the
server pull.

`backends/wellness/supabase/tests/member_row_sync_postgrest.py` now embeds a
small Supabase-shaped `CoreGateway` in front of bare PostgREST. It answers only
the synthetic sign-in/renewal calls and forwards `/rest/v1` traffic to real
PostgREST, where the real JWT verifier, database roles, RLS and RPC
implementation still enforce authorization. After the first committed journal
write it drops the response exactly once. The harness checks PostgreSQL, not
only the client:

- after the write: row `1`, tombstone `0`, durable operation receipts `1`
  (`1|0|1`), with non-null captured `local_day`;
- after delete: row `0`, tombstone `1`, receipts `2`, exactly one non-delete
  and one delete (`0|1|2|1|1`).

`tool/ci_static_contracts_test.py` now requires the real-core probe, drop
mechanism, feature composition, exact SQL states, printed probe evidence and
round-trip coverage so the integration cannot be removed silently.
`docs/wiki/Sync.md` documents the live public-core evidence in the same commit.

## Focused live evidence

`cargo check -p dutiva-core --example wellness-row-sync-probe --features
wellness` passed (`/home/ubuntu/wellness-probe-check-0174.log`, SHA-256
`47fcbd0e5dbfa8ef80ef984b21eaa23a5a38c44d9d84d45a25869d0531394a9b`).

`python3 backends/wellness/supabase/tests/member_row_sync_postgrest.py` passed
against disposable loopback-only `postgres:18` and `postgrest/postgrest:v14.1`
(`/home/ubuntu/wellness-core-postgrest-0174-final.log`, SHA-256
`9165426bbdd9d82414474a06d51d64de18afce86b25ab1b90d8c11aab937f0a2`). The exact
probe evidence was:

- write probe: entry `377058c4-9ca5-408f-b140-f332c4a430f9`,
  `retried_after_lost_response: true`, `pending_after_retry: false`, database
  state `1|0|1`;
- delete probe after reopening the encrypted vault:
  `absent_after_delete_sync: true`, database state `0|1|2|1|1`;
- final harness result: all hand-written journal retry/key-conflict/device/
  delete races, legacy direct delete ordering, never-present delete ordering,
  record delete race, and the real public Wellness core upsert/delete round
  trip passed.

The Python static contract suite passed 21/21 before mutation rehearsal
(`/home/ubuntu/static-0174-pre-mutation.log`, SHA-256
`5c4fa7ff70d8c635fafb800ad9e4cd51b5f366237c2741dbc00cb4477a53fe73`).

## Mutation evidence

Static mutation rehearsals restored every file byte-identically and the static
contract failed as required (`/home/ubuntu/mutations-0174-final.log`, SHA-256
`92b974f0b53936c465ca4086353e5ead42a9e34a8c1476b37613901469ba81c3`):

- weakening the exact write state assertion: `staticrc:1`;
- weakening the exact delete state assertion: `staticrc:1`;
- removing the probe's dropped-response/`Offline` expectation: `staticrc:1`.

A dynamic fixture mutation that disabled the committed-response drop failed as
required with `mutationrc:1`
(`/home/ubuntu/dynamic-0174-no-drop-mutation.log`, SHA-256
`b11c529edd08e42907d1b8df8df1a31628bb9f68af24b1e9b59965a3a30af807`): the first
sync returned `Ok(SyncReport ...)`, so the probe refused to accept it as
lost-response evidence. The harness was restored byte-identically afterward
(SHA-256 `13c152a80d2f52a001e20b273b7216a504e3c6e49d9e4ba8ec735a5b39c0afd8`).

## Architectural assessment

The implementation adds no product rule to the harness. The rule under test is
in `dutiva-core` and the server RPCs; the gateway only adapts Supabase's public
URL shape to bare disposable PostgREST. The probe uses the same public facade a
product adapter uses, rather than reaching into SQLite or calling the RPC with
hand-written facts.

## Boundaries

- This is disposable loopback integration evidence, not a Supabase hosted
  project, production deployment, production migration or member-data test.
- The auth endpoints are synthetic because bare PostgREST is not GoTrue; JWT
  verification, row security, RPC behavior and PostgreSQL state are real.
- The probe covers journal upsert exact retry and delete/tombstone round trip.
  Record items, habits, check-ins, guide rows and journey privacy still rely on
  their server/direct evidence and remain candidates for equivalent public-core
  integration coverage.
- No hosted AI provider, real member data, production endpoint, merge or
  deployment was involved.

## Final tree checks

Canonical `tool/gates.sh` passed on the final implementation tree with
`gatesrc:0` and ended `== all gates passed`
(`/home/ubuntu/gates-0174.log`, SHA-256
`7462591776a91e0b888cf49484eaf5cf6f1ebae9b38c37676341fdf2328489a9`). The run
included the Rust compile/test suites, product-feature composition checks,
WASM binding checks, dependency/security checks, generated-catalogue checks,
Flutter analysis/tests, browser release-WASM matrices, backend contract checks
and documentation validation.
