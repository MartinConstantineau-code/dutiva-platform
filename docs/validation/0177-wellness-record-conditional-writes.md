# Validation 0177: Wellness record conditional writes

Date: 2026-12-21  
Status: implemented; focused live, regression, mutation and canonical full-gate evidence passed

## Scope

Validation 0176 made journal writes conditional on server-issued revisions.
Issue #3's last-writer-wins defect also applied to Wellness health-record
rows: their server RPC assigned `sync_revision` but neither the client nor
the RPC used it as a compare-write precondition. This validation covers the
record collection only; habits, ticks, check-ins, day modes, guide rows and
journey switches remain separate slices rather than being silently treated
as fixed here.

## Reproduction and root cause

The pre-fix real-core drill synced one record item onto two encrypted device
vaults, staged a share on gamma and a delete of the same item on delta,
synced gamma first and then delta. Before the fix, delta's stale delete was
admitted unconditionally and gamma's first admitted shared row disappeared
(`/home/ubuntu/wellness-record-conflict-repro-0177-before.log`, SHA-256
`56cc43396d881d45e6c7e2caf6272cd52cc2ce844209d799197d377c6c38c612`). The
harness failed as required: gamma's converged record map was empty instead
of retaining the shared row.

The root cause matched the journal defect class: record admission carried no
authoritative base revision. Two offline mutations of one row therefore
collapsed to silent last-writer-wins even though every individual write was
authenticated, receipted and server ordered.

Implementation hardening exposed a second concrete rebasing defect in the
record event compatibility path used while the milestones switch is closed:
a pulled server row could overwrite a held local row's base metadata even
though the held mutation was not based on that newer server row. A later save
could then look newer than it really was. The merge now preserves a held
row's base and mutable facts while still rebasing clean event rows.

## Implementation

Server migration
`backends/wellness/supabase/migrations/20261221010000_record_conditional_writes.sql`
adds a ten-argument conditional `portal_record_sync_write` while keeping the
nine-argument legacy function as the client-cutover compatibility path. The
conditional form:

- accepts `p_base_revision` in addition to the existing exact operation
  identity and record facts;
- includes the base revision in the exact-operation receipt fingerprint;
- creates a genuinely new row only with no base;
- requires an update or delete of an existing server row to match the row's
  current server `sync_revision`;
- raises `sync_conflict` for a stale or impossible base without writing;
- keeps delete tombstones durable and returns the admitted server revision;
- preserves the legacy fingerprint byte-for-byte for old nine-argument
  receipts;
- lets an upgraded client's otherwise identical retry replay such a
  pre-conditional legacy receipt, while changing only the base on a new
  conditional receipt remains `key_conflict`.

Local migration `core/dutiva-core/src/migrations/0070_record_server_revisions.sql`
adds `server_revision` to encrypted record rows. The core now:

- reads the local row's authoritative server revision into `RecordPush`;
- sends it as `p_base_revision` through the Supabase adapter;
- requires the RPC response's returned server `revision`;
- writes that returned revision when the exact local revision is admitted;
- stores server revisions for rows replaced by a clean pull, which also
  reconciles a clean pre-upgrade row whose base metadata did not exist;
- preserves server revisions on the record event compatibility update path
  when the milestones switch is closed;
- leaves conflicted/held rows unrebased instead of guessing;
- marks a stale write `sync_conflict` instead of overwriting the first
  admitted server row;
- presents a visible unsynced conflicted record mutation as still pending
  rather than falsely reporting it as synchronized.

`core/dutiva-core/examples/wellness_row_sync_probe.rs` gains record modes so
the live drill can create, share, delete and read record rows through the
public Wellness facade. The PostgREST harness now exercises the conditional
record RPC directly: correct create/update/delete, exact receipt replay,
altered-operation `key_conflict`, base-only altered reuse `key_conflict`,
stale update `sync_conflict`, unknown-base update `sync_conflict`, stale
delete `sync_conflict`, upgraded retries replaying legacy pre-conditional
create/update receipts, and exact final PostgreSQL row/tombstone/receipt
state.

`tool/ci_static_contracts_test.py` requires the schema, core, adapter,
harness, probe and migration evidence end to end. `docs/wiki/Sync.md` and
`docs/wiki/Store-and-Encryption.md` document the behavior in the same commit.

## Regression evidence

The focused Rust regression
`api::tests::a_stale_record_delete_is_refused_without_overwriting_the_shared_row`
passes: the first admitted share remains server truth, the second device's
stale delete is marked `sync_conflict`, no tombstone or third receipt is
written, and the first device still sees the shared row as synchronized.
`api::tests::a_clean_legacy_record_row_reconciles_its_server_revision_on_pull`
passes: a clean row written before base metadata existed is rebased from the
authoritative server pull, after which a conditional share succeeds.
`api::tests::a_refused_record_share_remains_visibly_pending` passes: a
visible refused record mutation remains pending with `sync_conflict` instead
of being falsely presented as synchronized.
`api::tests::a_held_record_event_keeps_its_base_when_milestones_are_closed`
passes: the milestones-closed compatibility merge does not rebase a held
event to the newer server row it never saw. The
Wellness core suite passed 404 tests with one pre-existing ignored test
(`/home/ubuntu/wellness-core-tests-0177.log`, SHA-256
`28c04083bc43e3d0a7ad33c9cb0b8372b24a331ef142b9f6dd16395bf30b7cda`).

`cargo clippy -p dutiva-core --features wellness --all-targets -- -D warnings`
passed (`/home/ubuntu/clippy-0177.log`, SHA-256
`745a194c7717a9f3051e4806935283df7cfc68a60f88a7d76fe260be9e7a9bc1`). The
Wellness migration contract passed (`/home/ubuntu/wellness-migration-contract-0177.log`,
SHA-256 `1f7fc024ec7ea2ab147e8fb0c4c158a66972fef04508d3820a5eeda117158ca7`),
and the migration scanner passed (`/home/ubuntu/migration-scanner-0177.log`,
SHA-256 `6f283ee6225d2cef4c0127d95456a6f954c45141c92b97dd89016cb1c630e8f4`).

## Focused live evidence

`python3 backends/wellness/supabase/tests/member_row_sync_postgrest.py` passed
against disposable loopback-only `postgres:18` and `postgrest/postgrest:v14.1`
(`/home/ubuntu/wellness-record-conditional-0177-final.log`, SHA-256
`c513797a890cc1bb48a2dae0ae817c0da4958e759d98ae02bfd5e2a967abaa89`). The
final evidence included:

- validation 0176's journal conditional write/delete/clock-skew evidence and
  real-core same-row conflict preservation;
- direct conditional record create/update/delete evidence, including exact
  replay, altered-operation `key_conflict`, base-only altered reuse
  `key_conflict`, stale-update, unknown-base-update and stale-delete
  `sync_conflict`, and upgraded retries replaying legacy pre-conditional
  create/update receipts;
- direct conditional PostgreSQL state `0|1|3`: no row remained after the
  correct-base delete, one durable tombstone existed, and exactly the three
  successful create/update/delete operations held receipts;
- the same-row real-core record conflict probe: item
  `6b252169-62b4-4810-aa68-710fdbd918b9`, authoritative `mira_shared=true`,
  delta's stale delete rejected, exact PostgreSQL state `1|2|0`.

The exact `1|2|0` means one shared server row, two durable operation receipts
(the original row creation and gamma's successful share), and no tombstone;
delta's conflicting delete wrote no receipt.

## Mutation evidence

Static mutation rehearsals restored every file byte-identically and failed as
required (`/home/ubuntu/mutations-0177-static.log`, SHA-256
`9acee453b953001386912a7f55bd133e568df6c290a3a1aa4be3ef34a17c9b11`):

- removing the base revision from the server receipt-fingerprint contract:
  `staticrc:1`;
- disconnecting legacy-receipt compatibility: `staticrc:1`;
- removing the core's durable server-revision writeback contract:
  `staticrc:1`;
- removing the milestones-closed held-event rebase guard: `staticrc:1`;
- making a conflicted visible record falsely synchronized: `staticrc:1`;
- removing the visible-pending regression contract: `staticrc:1`;
- removing the held-event base regression contract: `staticrc:1`;
- removing the harness's same-row record conflict assertion: `staticrc:1`;
- removing the adapter's record base payload contract: `staticrc:1`;
- removing the probe's record-share mode contract: `staticrc:1`.

A dynamic mutation removed only `"p_base_revision": i.base_revision` from the
Supabase adapter. The live harness failed as required with `mutationrc:1`
(`/home/ubuntu/dynamic-0177-no-base-mutation.log`, SHA-256
`b064990cc293b1f2eb04e0aafe6c3b37fbc5ae62ffa6d4baa68871c20ff1998e`):
gamma's first admitted same-row record share was overwritten by delta's
stale delete. The adapter was restored byte-identically afterward (SHA-256
`92129751aea189c6509fe292a1a101efa74fd72e8d77d10ac938c2d5af09149f`).

A second dynamic mutation replaced the milestones-closed held-event base
guard with an unconditional rebase. The focused regression failed as required
with `mutationrc:101` (`/home/ubuntu/dynamic-0177-held-event-base-mutation.log`,
SHA-256 `5be674ad3546c327e9982195c37ec4c6390f3976c7c253360e746361b3626db9`);
the mutation made the test observe base `Some(2)` instead of the correct
stale base `Some(1)`. The source was restored byte-identically afterward
(SHA-256 `e6f8d487260606bb295b9bf5b525c4756da9153b43fee42c5e17524cb64008c0`).

## Architectural assessment

The conditional-write rule is implemented in PostgreSQL's admission
transaction, not in the harness or either UI. The Rust core only carries the
base the server issued and preserves uncertainty fail-closed. The Flutter and
UniFFI public surfaces did not change, so binding regeneration is not required
for this validation.

The record collection has no member-facing conflict-resolution experience in
this slice. The implemented floor is that the server never silently accepts a
stale write and the device never discards the held local mutation or presents
visible conflicted data as synchronized. A future product decision can choose
how the member compares or resolves those mutations; that decision is
separate from the now-implemented conditional-write prerequisite.

## Boundaries

- This is disposable loopback evidence, not hosted Supabase, production,
  production migration or member-data evidence.
- The nine-argument legacy RPC remains admitted during client cutover with
  its historic unconditional behavior. That compatibility window cannot
  provide same-row conflict safety for clients still using it. Retiring it or
  otherwise hardening old-client/direct-write admission is a rollout decision
  outside this validation; no policy is invented here.
- A conflicted local delete is hidden as a delete even though it remains
  held for synchronization. The live drill therefore proves preservation
  through exact server/client convergence state, not a member-facing deleted
  row. Exact conflict-resolution UX remains undecided.
- This validation does not claim conditional-write remediation for habits,
  ticks, check-ins, day modes, guide rows or journey switches.
- No hosted AI provider, real member data, production endpoint, merge or
  deployment was involved.

## Final tree checks

Canonical `tool/gates.sh` passed on the exact final tree, including the Rust,
binding, Flutter, backend-contract, mutation-sensitive static-contract and
browser-matrix gates (`/home/ubuntu/gates-0177.log`, SHA-256
`de6207b35e466b0a47482db6c85fda75e4050896578e5f1c1ad6455df98f2e87`).
