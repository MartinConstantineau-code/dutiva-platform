# Validation 0175: Wellness multi-device journal convergence

Date: 2026-12-21  
Status: implemented; focused live evidence and canonical full gates passed

## Scope

Issue #3 requires server-ordered Wellness synchronization to survive exact
retries, deletes, tombstones and concurrent devices. Validation 0174 proved
that one real public-core client could exact-retry a lost committed write and
delete through a reopened encrypted vault. It did not yet prove the realistic
multi-device composition: two encrypted local vaults belonging to one member,
independent concurrent writes, server pull/replace behavior, and a delete
propagating while the other device still holds offline work.

## Reproduction and root cause

Before this validation the real-core drill used only one local Wellness
vault. Direct hand-written RPC races proved server admission ordering, but no
executable test showed whether two public-core devices converged to the same
journal rows after concurrent pushes or whether a tombstoned row stayed absent
on a device that also had an unsynced local write.

The root cause was again missing integration evidence rather than a proven
product defect: single-device client behavior and server concurrency behavior
were validated separately, not together.

## Implementation

`core/dutiva-core/examples/wellness_row_sync_probe.rs` remains validation-only
tooling and now has two additional public-facade modes:

- `stage` signs in through the synthetic loopback auth shape, writes a journal
  page locally, and requires it to remain pending without syncing;
- `pull` performs the real public `sync` and returns the exact local journal
  ids, bodies and pending flags.

`backends/wellness/supabase/tests/member_row_sync_postgrest.py` now uses those
modes to run this sequence against disposable PostgreSQL/PostgREST:

1. alpha and beta encrypted vaults stage distinct journal writes concurrently;
2. both devices sync concurrently once, then sync concurrently again as the
   defined convergence point;
3. both devices must contain exactly the alpha and beta rows, with exact
   bodies and no pending flags;
4. beta stages a third page offline;
5. alpha deletes its page and syncs;
6. beta syncs, pushing its offline page while pulling alpha's tombstone;
7. alpha syncs again;
8. both devices must contain exactly the two beta pages and must not contain
   alpha's deleted page.

The harness then verifies PostgreSQL rather than trusting client output. For
the three multi-device rows it requires `0|1|2|2|4|3|1`:

- zero alpha rows;
- one alpha tombstone;
- two surviving beta rows;
- two surviving rows with non-null member-local `local_day`;
- four durable operation receipts;
- three non-delete receipts;
- one delete receipt.

`tool/ci_static_contracts_test.py` now requires the multi-device probe modes,
convergence assertions, exact database state and printed evidence.
`docs/wiki/Sync.md` documents the behavior in the same commit.

## Focused live evidence

`cargo check -p dutiva-core --example wellness-row-sync-probe --features
wellness` passed (`/home/ubuntu/wellness-probe-check-0175.log`, SHA-256
`786ea6d1bd4173a123fc6459ac9b63513a8ebd849080bfcc097e443160660dcc`).

`python3 backends/wellness/supabase/tests/member_row_sync_postgrest.py` passed
against disposable loopback-only `postgres:18` and `postgrest/postgrest:v14.1`
(`/home/ubuntu/wellness-core-multidevice-0175.log`, SHA-256
`1365ed1cf96784b33be3f37e33c4d48fcb75b929f64b09e65bbf13939b0c66be`). The exact
probe evidence was:

- validation 0174's lost-response write still passed: database state `1|0|1`;
- validation 0174's vault-reopen delete still passed: database state
  `0|1|2|1|1`;
- alpha row `e0312b29-4006-46a9-886d-38cf0327e363` was deleted;
- beta row `38c87fc9-7011-4f3a-9748-7a055f56d438` survived;
- beta offline row `b5e3e7f1-ae12-4f45-8029-4d4adf0534ef` survived;
- final multi-device PostgreSQL state was exactly `0|1|2|2|4|3|1`;
- the final harness result included all prior RPC races plus the real-core
  upsert/delete round trip and multi-device convergence.

The Python static contract suite passed 21/21 before mutation rehearsal
(`/home/ubuntu/static-0175-pre-mutation.log`, SHA-256
`019d928826775c4ff088cfb2dd8c548ff4b0b49c6b6f2bc898976dca7df0357b`).

## Mutation evidence

Static mutation rehearsals restored every file byte-identically and the static
contract failed as required (`/home/ubuntu/mutations-0175-final.log`, SHA-256
`33a06c85445daebb36cfb53f1e9f64ab9ab66affa7fa6ef3f85a263dd04e34d9`):

- weakening the exact multi-device database state assertion: `staticrc:1`;
- weakening the required final convergence coverage wording: `staticrc:1`;
- removing the staged row's pending-state assertion: `staticrc:1`.

A dynamic mutation removed `core.sync()` from only the probe's `pull` mode. The
harness failed as required with `mutationrc:1`
(`/home/ubuntu/dynamic-0175-pull-no-sync-mutation.log`, SHA-256
`b739417f160706772bf0a0ababba714b32eb9c61a0646d1064ecef8756d85416`): alpha's
converged view kept only its local row instead of both device rows. The probe
was restored byte-identically afterward (SHA-256
`3e7676e6f6f0246865807ada56f182321011d34c775bf946c670eb131aa57f29`).

## Architectural assessment

No rule moved into the harness. The probe writes, deletes and syncs only
through `WellnessCore`; the server remains authoritative through the same RPC,
RLS, tombstone and receipt implementation used by the existing direct races.
The gateway still only adapts Supabase's public URL/auth shape to bare
loopback PostgREST.

## Boundaries

- This is disposable loopback evidence, not hosted Supabase, production,
  production migration or member-data evidence.
- Concurrent means overlapping real client processes and HTTP requests in the
  drill; the first pull is intentionally nondeterministic, so only the second
  pull is the required convergence point.
- The drill covers independent writes on two devices and a delete propagated
  while another independent write is pending. It does not yet prove two
  devices editing the same journal row concurrently.
- It does not simulate clock skew: timestamps still come from the host clock.
  Server ordering and revision evidence remain the control for skew rather
  than client timestamps.
- No hosted AI provider, real member data, production endpoint, merge or
  deployment was involved.

## Final tree checks

Canonical `tool/gates.sh` passed on the final implementation tree with
`gatesrc:0` and ended `== all gates passed`
(`/home/ubuntu/gates-0175.log`, SHA-256
`84b99023f1cfaa6ae75a4142d5d1a6342fbb0994266a30381f3405f2e6f8718b`). The run
included the Rust compile/test suites, product-feature composition checks,
WASM binding checks, dependency/security checks, generated-catalogue checks,
Flutter analysis/tests, browser release-WASM matrices, backend contract checks
and documentation validation.
