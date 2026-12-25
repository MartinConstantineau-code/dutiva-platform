# Validation 0179: Wellness habit conditional writes

Date: 2026-12-21  
Status: implemented; focused live, regression, mutation and canonical full-gate evidence passed

## Scope

Validations 0176 through 0178 made Wellness journal, health-record and
field-guide writes conditional on server-issued revisions. Issue #3's
last-writer-wins defect also applied to habits: their server RPC assigned
`sync_revision` but neither the client nor the RPC used it as a
compare-write precondition. This validation covers habit rows only. Habit
ticks, check-ins, day modes and journey switches remain separate slices:
ticks in particular need a durable authoritative representation of an
intentionally absent tick, which is not the same problem as the existing-row
habit write solved here.

## Reproduction and root cause

The legacy seven-argument habit RPC preserves the pre-fix admission contract
during client cutover. The live drill uses it to reproduce the original
defect directly: one row is created, a first low-battery edit is admitted,
and an independently staged overwrite is then admitted without any base
check. PostgreSQL converges to the later overwrite and holds three successful
mutation receipts (`state=1|3`). That is silent last-writer-wins, not conflict
evidence.

The root cause matched the journal/record/guide defect class: habit admission
carried no authoritative base revision. Two offline mutations of one habit
therefore collapsed to write order even though every individual write was
authenticated, receipted and server ordered.

## Implementation

Server migration
`backends/wellness/supabase/migrations/20261221030000_habit_conditional_writes.sql`
adds an eight-argument conditional `portal_habit_sync_write`, while keeping
the seven-argument legacy function as the client-cutover compatibility path.
The conditional form:

- accepts `p_base_revision` in addition to the exact operation identity and
  mutation facts;
- includes the base revision in the exact-operation receipt fingerprint;
- creates a genuinely new row only with no base;
- requires a mutation of an existing server row to match its current server
  `sync_revision`;
- raises `sync_conflict` for a stale, unknown or impossible base without
  writing;
- returns the admitted server revision;
- preserves the legacy fingerprint byte-for-byte for old receipts;
- lets an upgraded client's otherwise identical retry replay such a
  pre-conditional legacy receipt, while changing only the base on a new
  conditional receipt remains `key_conflict`;
- serializes independent operations for the same member row in the admission
  transaction.

Local migration `core/dutiva-core/src/migrations/0072_habit_server_revisions.sql`
adds `server_revision` to encrypted habit rows. The core now:

- reads each row's authoritative server revision into `HabitPush`;
- sends it as `p_base_revision` through the Supabase adapter;
- requires the RPC response's returned server `revision`;
- writes that returned revision when the exact local revision is admitted;
- stores server revisions for rows replaced by a clean pull, which also
  reconciles a clean pre-upgrade row whose base metadata did not exist;
- leaves conflicted/held rows unrebased instead of guessing;
- marks a stale write `sync_conflict` instead of overwriting the first
  admitted server row;
- presents a visible conflicted habit edit as still pending rather than
  falsely reporting it as synchronized.

`core/dutiva-core/examples/wellness_row_sync_probe.rs` gains habit modes so
the live drill can create, edit and archive habit state through the public
Wellness facade. The PostgREST harness now exercises the conditional RPC
directly: correct create/update/archive, exact receipt replay,
altered-operation `key_conflict`, base-only altered reuse `key_conflict`,
stale and unknown-base `sync_conflict`, upgraded retries replaying legacy
pre-conditional receipts, a timed same-base race, and exact final PostgreSQL
row/receipt state.

`tool/ci_static_contracts_test.py` requires the schema, core, adapter,
harness, probe and migration evidence end to end. `docs/wiki/Sync.md` and
`docs/wiki/Store-and-Encryption.md` document the behavior in the same commit.

## Regression evidence

The focused Rust regressions pass:

- `api::tests::a_stale_habit_removal_is_refused_without_overwriting_the_small_version`:
  the first admitted low-battery edit remains server truth, the second
  device's stale archive is marked `sync_conflict`, no third receipt is
  written, and the first device still sees the edit as synchronized;
- `api::tests::a_refused_habit_edit_remains_visibly_pending`: a visible
  conflicting edit remains pending with `sync_conflict` rather than being
  falsely presented as synchronized;
- `api::tests::a_clean_legacy_habit_reconciles_its_server_revision_on_pull`:
  a clean row written before base metadata existed is rebased from the
  authoritative server pull, after which a conditional edit succeeds.

The Wellness core suite passed 411 tests with one pre-existing ignored test
(`/home/ubuntu/wellness-core-tests-0179.log`, SHA-256
`900939eb9b542ac00f978793df10a3474210f84805dd372f32ec1a76d922ea6a`).
`cargo clippy -p dutiva-core --features wellness --all-targets -- -D warnings`
passed (`/home/ubuntu/clippy-0179.log`, SHA-256
`6740cbb9a3fc45fbc36035ed9f4d30d2a5d73486f28f34cad06ed1e97cf0c4cc`). The
Wellness migration contract passed
(`/home/ubuntu/wellness-migration-contract-0179.log`, SHA-256
`7f41132a37b1d1b151ee6817ed8a067e4b4d09a2e2061dc267f9aa4ab8a82742`), and the
migration scanner passed (`/home/ubuntu/migration-scanner-0179.log`, SHA-256
`fe008aab760eb03ccac7578e2b84665b1b50b0d7f855b17a0c7a8d039435b658`).

## Focused live evidence

`python3 backends/wellness/supabase/tests/member_row_sync_postgrest.py` passed
against disposable loopback-only `postgres:18` and `postgrest/postgrest:v14.1`
(`/home/ubuntu/wellness-habit-conditional-0179-final.log`, SHA-256
`51c53ee732c92c77b0b6c694587f1e772716e52b83adc1dd73f0bbfe904e5a8f`). The final
evidence included:

- validations 0176 through 0178's journal, record and guide conditional-write
  and real-core same-row conflict evidence;
- the legacy habit last-writer-wins reproduction converging to the stale
  overwrite with exact state `1|3`;
- a timed same-base conditional habit race admitting exactly one write,
  refusing the other as `sync_conflict`, and leaving exactly the winner's
  low-battery version plus two mutation receipts;
- direct conditional habit create/update/archive evidence, including exact
  replay, altered-operation `key_conflict`, base-only altered reuse
  `key_conflict`, stale-update and unknown-base-update `sync_conflict`,
  upgraded retries replaying legacy pre-conditional create/update receipts,
  and exact final state `1|4` (one archived row, four successful mutation
  receipts);
- the real-core same-row habit probe: gamma's first admitted offline
  low-battery edit remained authoritative, delta's stale archive was
  rejected, and PostgreSQL held exact state `1|2`.

## Mutation evidence

Static mutation rehearsals restored every file byte-identically and failed as
required (`/home/ubuntu/mutations-0179-static.log`, SHA-256
`229eea4f809475f30313556cfa9418bb7009d2ee24e59ab4fb472fcb16ab68b2`) for the
server base argument, base-bearing receipt fingerprint,
legacy-replay compatibility, conditional upsert guard, conflict refusal,
local schema column/version, core base field, server-revision writeback,
visible-pending rule, adapter base payload/fetch regression, stale-habit
regression contract, harness race proof and probe archive mode.

A dynamic mutation removed only `"p_base_revision": h.base_revision` from the
Supabase adapter, causing PostgREST to choose the legacy unconditional
overload. The live harness failed as required with `mutationrc:1`: gamma's
first admitted low-battery edit was present immediately after gamma synced,
then delta's stale archive overwrote it and the final gamma pull was empty.
The adapter was restored byte-identically afterward
(`/home/ubuntu/dynamic-0179-no-base-mutation.log`, SHA-256
`aecae01b7c8d8073203d9921d9f229f6604682ff67e34f6ff3dfc568b08c77b5`; restored
adapter SHA-256 `909b20e9922a4398aa82629a1152eaa444d5b0dff2687478dc57bb8ee3bc3080`).

## Architectural assessment

The conditional-write rule is implemented in PostgreSQL's admission
transaction, not in the harness or either UI. The Rust core only carries the
base the server issued and preserves uncertainty fail-closed. The Flutter and
UniFFI public surfaces did not change, so binding regeneration is not required
for this validation.

Habit rows have no member-facing conflict-resolution experience in this
slice. The implemented floor is that the server never silently accepts a
stale write and the device never discards the held local mutation or presents
visible conflicted data as synchronized. A future product decision can choose
how the member compares or resolves those mutations; that decision is
separate from the now-implemented conditional-write prerequisite.

## Boundaries

- This is disposable loopback evidence, not hosted Supabase, production,
  production migration or member-data evidence.
- The seven-argument legacy RPC remains admitted during client cutover with
  its historic unconditional behavior. That compatibility window cannot
  provide same-row conflict safety for clients still using it. Retiring it or
  otherwise hardening old-client/direct-write admission is a rollout decision
  outside this validation; no policy is invented here.
- A conflicted local archive is hidden as an archive even though it remains
  held for synchronization. The live drill therefore proves preservation
  through exact server/client convergence state, not a member-facing archived
  row. Exact conflict-resolution UX remains undecided.
- This validation does not claim conditional-write remediation for habit
  ticks, check-ins, day modes or journey switches.
- No hosted AI provider, real member data, production endpoint, merge or
  deployment was involved.

## Final tree checks

Canonical `tool/gates.sh` passed on the exact final tree
(`/home/ubuntu/gates-0179.log`, SHA-256
`33d462246e9d40e39fc8894146f391aa8ef7c634cb3951b78af3cdab5941e955`). This
includes the required Rust, Flutter, binding-parity, migration-contract,
static-contract, generated-artifact, accessibility/browser-matrix,
dependency-security and documentation gates.
