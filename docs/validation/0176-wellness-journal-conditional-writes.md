# Validation 0176: Wellness journal conditional writes

Date: 2026-12-21  
Status: implemented; focused live evidence and canonical full gates passed

## Scope

Issue #3 requires server-issued revisions and conditional writes for Wellness
journal rows. Validation 0175 proved that independent rows on two devices
converged and that a delete propagated while other offline work survived. It
explicitly did not cover two devices editing the same journal row offline.

## Reproduction and root cause

The pre-fix drill staged one synced journal row onto two encrypted device
vaults, edited that same row offline on both devices, synced gamma first and
then delta. Before the fix, gamma's first admitted `gamma offline edit` was
replaced by delta's stale `delta offline edit` after convergence
(`/home/ubuntu/wellness-conflict-repro-0176-before.log`, SHA-256
`144bce548e041700a5136cc1a5e4583e7c36ed21895cff642bfb4155c5dad211`). The
harness failed as required because the first admitted edit did not remain
authoritative.

The root cause was that journal admission carried no authoritative base
revision. The server assigned `sync_revision`, but neither the client nor the
RPC used it as a compare-write precondition. Two offline edits therefore
collapsed to silent last-writer-wins even though every individual write was
authenticated, receipted and server ordered.

## Implementation

Server migration
`backends/wellness/supabase/migrations/20261221000000_journal_conditional_writes.sql`
adds an eight-argument conditional `portal_journal_sync_write` while keeping
the seven-argument legacy function as the client-cutover compatibility path.
The conditional form:

- accepts `p_base_revision` in addition to the existing exact operation
  identity and journal facts;
- includes the base revision in the exact-operation receipt fingerprint;
- creates a genuinely new row only with no base;
- requires an update or delete of an existing server row to match the row's
  current server `sync_revision`;
- raises `sync_conflict` for a stale or impossible base without writing;
- keeps delete tombstones durable and returns the admitted server revision;
- preserves the legacy fingerprint byte-for-byte for old seven-argument
  receipts;
- lets an upgraded client's otherwise identical retry replay such a
  pre-conditional legacy receipt, while changing only the base on a new
  conditional receipt remains `key_conflict`.

Local migration `core/dutiva-core/src/migrations/0069_journal_server_revisions.sql`
adds `server_revision` to encrypted journal rows. The core now:

- reads the local row's authoritative server revision into `JournalPush`;
- sends it as `p_base_revision` through the Supabase adapter;
- requires the RPC response's returned server `revision`;
- writes that returned revision when the exact local revision is admitted;
- stores server revisions for rows replaced by a clean pull, which also
  reconciles a clean pre-upgrade row whose base metadata did not exist;
- leaves conflicted/held rows unrebased instead of guessing;
- marks a stale write `sync_conflict`, preserving the device's local words;
- presents those unsynced conflicting words as still pending rather than
  falsely reporting them as synchronized.

`core/dutiva-core/examples/wellness_row_sync_probe.rs` gains `stage-edit` so
the live drill can modify one existing row through the public Wellness facade.
The PostgREST harness now also exercises the conditional RPC directly:
correct create/update/delete, exact receipt replay, altered-operation
`key_conflict`, base-only altered reuse `key_conflict`, stale update
`sync_conflict`, unknown-base update `sync_conflict`, stale delete
`sync_conflict`, an upgraded retry replaying a
legacy pre-conditional receipt, explicit past-versus-future device-clock skew
refusal, and exact final PostgreSQL
row/tombstone/receipt state.

`tool/ci_static_contracts_test.py` requires the schema, core, adapter,
harness, probe and migration evidence end to end. `docs/wiki/Sync.md` and
`docs/wiki/Store-and-Encryption.md` document the behavior in the same commit.

## Regression evidence

The focused Rust regression
`api::tests::a_stale_journal_edit_is_refused_without_losing_the_local_words`
passes: the first admitted device write remains server truth, the second
device's stale write is marked `sync_conflict`, its local words remain on
that device as pending, and its base revision is not silently advanced.
`api::tests::a_clean_legacy_journal_row_reconciles_its_server_revision_on_pull`
passes: a clean row written before base metadata existed is rebased from the
authoritative server pull, after which a conditional edit succeeds. The
Wellness core suite passed 400 tests with one pre-existing ignored test
(`/home/ubuntu/wellness-core-tests-0176.log`, SHA-256
`b546acf3dcbf9f141aa71ea6eb51319254f692c6c7a62c5bffc6bbc75564a6c3`).

`cargo clippy -p dutiva-core --features wellness --all-targets -- -D warnings`
passed (`/home/ubuntu/clippy-0176.log`, SHA-256
`b006a1bddb641832abf59d5d9a2e91cc21aaa1fb9b692ffe5d1025838910247c`). The
Wellness migration contract passed (`/home/ubuntu/wellness-migration-contract-0176.log`,
SHA-256 `8542ce26dbae8d1cacebf0dd163fc0e250e3a1ec3cb2913ac029bd05f4cb35d4`).

## Focused live evidence

`python3 backends/wellness/supabase/tests/member_row_sync_postgrest.py` passed
against disposable loopback-only `postgres:18` and `postgrest/postgrest:v14.1`
(`/home/ubuntu/wellness-core-conditional-0176.log`, SHA-256
`cd58a9354cc010e01e37c1d52f50b3d98f577a8f62a2eec75fccd3b829889b0a`). The
final evidence included:

- validation 0174's lost-response write: state `1|0|1`;
- validation 0174's vault-reopen delete: state `0|1|2|1|1`;
- validation 0175's multi-device convergence: state `0|1|2|2|4|3|1`;
- direct conditional create/update/delete evidence, including exact replay,
  altered-operation `key_conflict`, base-only altered reuse `key_conflict`,
  stale-update, unknown-base-update and stale-delete `sync_conflict`,
  upgraded retries replaying legacy pre-conditional create/update receipts,
  and clock-skew state `1|2|0` (the past-clock first write stayed
  authoritative; the future-clock stale write wrote no receipt or tombstone);
- the same-row real-core conflict probe: row
  `b4b0a3bd-cf47-4e5a-9344-bb456e924bab`, authoritative body
  `gamma offline edit`, delta's conflicting body preserved pending, exact
  PostgreSQL state `1|2`.

The exact `1|2` means one server row with gamma's first admitted body and two
durable operation receipts (the original shared-row creation and gamma's
successful edit); delta's conflicting mutation wrote no receipt.

The static contract suite passed 22/22
(`/home/ubuntu/static-contracts-0176-final.log`, SHA-256
`c5d26ff48b2255e3a5f805752b3a795093000ff28ce7bd586c4d869e928f4891`).

## Mutation evidence

Static mutation rehearsals restored every file byte-identically and failed as
required (`/home/ubuntu/mutations-0176-static.log`, SHA-256
`edfdb357ff05711550901fe0e54a09bbfb137138fdfc06cd871afdc4f0171202`):

- removing the base revision from the receipt fingerprint contract:
  `staticrc:1`;
- removing the legacy-receipt compatibility fingerprint contract:
  `staticrc:1`;
- removing the harness's same-row conflict assertion wording: `staticrc:1`;
- removing the harness's clock-skew assertion wording: `staticrc:1`;
- removing the core's durable server-revision writeback contract:
  `staticrc:1`;
- removing the public pending-sync evidence for a refused journal write:
  `staticrc:1`.

A dynamic mutation removed only `"p_base_revision": e.base_revision` from the
Supabase adapter. The live harness failed as required with `mutationrc:1`
(`/home/ubuntu/dynamic-0176-no-base-mutation.log`, SHA-256
`74bcaf0a7b09e3aa220876f67fa75cb90149178e43e8e5bf57d81fcdeb4103ba`):
gamma's first admitted same-row edit was overwritten by delta's stale edit.
The adapter was restored byte-identically afterward (SHA-256
`76eb6175ae73cc65cb9cf6a113157427d6ebb4c9e752a670e0cc91e5d0ebefef`).

## Architectural assessment

The conditional-write rule is implemented in PostgreSQL's admission
transaction, not in the harness or either UI. The Rust core only carries the
base the server issued and preserves uncertainty fail-closed. The Flutter and
UniFFI public surfaces did not change, so binding regeneration is not required
for this validation.

The conflict-resolution member experience is intentionally not invented here.
The implemented floor is that the server never silently accepts a stale write
and the device never discards the member's conflicting local words or
presents them as synchronized. A future
product decision can choose how the member compares or resolves those words;
that decision is separate from the now-implemented conditional-write
prerequisite.

## Boundaries

- This is disposable loopback evidence, not hosted Supabase, production,
  production migration or member-data evidence.
- The seven-argument legacy RPC remains admitted during client cutover with
  its historic unconditional behavior. That compatibility window cannot
  provide same-row conflict safety for clients still using it. Retiring it or
  otherwise hardening old-client/direct-write admission is a rollout decision
  outside this validation; no policy is invented here.
- The drill proves same-row update conflicts and conditional delete admission.
  It does not implement member-facing conflict-resolution UX. The public
  journal row now remains truthfully pending, but the exact `sync_conflict`
  code and resolution choices are not yet exposed through the member-facing
  binding/UI surface.
- Explicit clock-skew evidence is included: a write carrying a 1970 device
  timestamp and correct base is admitted before a write carrying a 2999 device
  timestamp and stale base, and the future-clock write is refused. Server
  revisions, not device clocks, order admission.
- No hosted AI provider, real member data, production endpoint, merge or
  deployment was involved.

## Final tree checks

Canonical `tool/gates.sh` passed on the final implementation tree with
`gatesrc:0` and ended `== all gates passed`
(`/home/ubuntu/gates-0176.log`, SHA-256
`15c4b62c92506b8c15f455768a353b0ba6b9e1e15f808674e4ad9ac9dd09d84f`). The run
included the Rust compile/test suites, product-feature composition checks,
WASM binding checks, dependency/security checks, generated-catalogue checks,
Flutter analysis/tests, browser release-WASM matrices, backend contract checks
and documentation validation.
