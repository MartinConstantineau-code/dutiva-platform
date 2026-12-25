# Validation 0180: Wellness habit-tick conditional writes

Date: 2026-12-21  
Status: implemented; focused live, regression, mutation and canonical full-gate evidence passed

## Scope

Validation 0179 made habit rows conditional on server-issued revisions. Habit
ticks had the same last-writer-wins defect with an additional absent-state
problem: a tick's member-visible fact is physical presence in
`portal_habit_logs`, while an untick physically deletes that row. A durable
server revision therefore cannot be represented by the physical row alone.
This validation covers tick present/absent state only. Check-ins, day modes
and journey switches remain separate slices.

## Reproduction and root cause

The legacy four-argument tick RPC preserves the pre-fix admission contract
during client cutover. The live drill uses it to reproduce the original
defect directly: a tick is admitted, an untick is admitted, and an
independently staged retick is then admitted without any base check.
PostgreSQL converges to the later retick with exact state `1|1|3` (one
physical row, authoritative state present, three successful mutation
receipts). That is silent last-writer-wins, not conflict evidence.

The root cause was twofold:

1. tick admission carried no authoritative base revision; and
2. after an untick there was no durable per-key server state against which a
   later retick or repeated untick could be compared.

## Implementation

Server migration
`backends/wellness/supabase/migrations/20261221040000_habit_tick_conditional_writes.sql`
adds `portal_habit_log_states`, keyed by habit/day, as synchronization
authority for both present and intentionally absent tick states. It is
select-only to the owning member and is not member-editable content. Existing
physical rows are backfilled as present states. Legacy direct physical
inserts/deletes maintain the same state rows by trigger in the same
transaction, while the member-visible legacy model remains unchanged: a
present tick is still exactly a row in `portal_habit_logs`.

The migration keeps the four-argument legacy RPC as the client-cutover
compatibility path and adds a five-argument conditional form. The conditional
form:

- accepts `p_base_revision` in addition to the exact operation identity and
  mutation facts;
- includes the base revision in the exact-operation receipt fingerprint;
- writes a previously unknown state only with no base;
- requires a mutation of a known present or absent state to match its current
  server `sync_revision`;
- raises `sync_conflict` for a stale, unknown or impossible base without
  writing;
- advances the state revision only when present changes to absent or absent
  changes to present;
- returns the admitted authoritative state revision;
- preserves the legacy fingerprint byte-for-byte for old receipts;
- lets an upgraded client's otherwise identical retry replay such a
  pre-conditional legacy receipt, while changing only the base on a new
  conditional receipt remains `key_conflict`;
- serializes independent operations for the same member tick state in the
  admission transaction;
- writes the authoritative state and physical presence/absence in one
  transaction, so either both are durable or neither is.

Local migration `core/dutiva-core/src/migrations/0073_habit_tick_server_revisions.sql`
adds `server_revision` to encrypted tick rows. The core now:

- reads each tick state's authoritative server revision into
  `HabitTickPush`;
- sends it as `p_base_revision` through the Supabase adapter;
- requires the RPC response's returned server `revision`;
- writes that returned revision when the exact local revision is admitted;
- fetches `portal_habit_log_states`, including authoritative absent states;
- stores server revisions for tick states replaced by a clean pull, which
  also reconciles a clean pre-upgrade row whose base metadata did not exist;
- leaves conflicted/held rows unrebased instead of guessing;
- marks a stale write `sync_conflict` instead of overwriting the first
  admitted server state;
- presents a visible conflicted retick as still pending rather than falsely
  reporting it as synchronized, with the error condition correctly scoped to
  the matching habit/day.

`core/dutiva-core/examples/wellness_row_sync_probe.rs` gains tick modes so
the live drill can tick, untick and inspect state through the public Wellness
facade. The PostgREST harness now exercises the conditional RPC directly:
correct create/retick/untick, exact receipt replay, altered-operation
`key_conflict`, base-only altered reuse `key_conflict`, stale and unknown-base
`sync_conflict`, an upgraded retry replaying a legacy pre-conditional receipt,
a timed same-base race, never-present untick absent authority, direct legacy
insert/delete state maintenance, and exact final PostgreSQL state/receipt
state.

`tool/ci_static_contracts_test.py` requires the schema, core, adapter,
harness, probe and migration evidence end to end. `docs/wiki/Sync.md` and
`docs/wiki/Store-and-Encryption.md` document the behavior in the same commit.

## Regression evidence

The focused Rust regressions pass:

- `api::tests::a_stale_tick_retick_is_refused_without_overwriting_the_untick`:
  the first admitted untick remains server truth, the second device's stale
  retick is marked `sync_conflict`, no third receipt is written, and the
  first device still sees the untick as synchronized;
- `api::tests::clean_legacy_tick_states_reconcile_their_server_revisions_on_pull`:
  clean present and absent states written before base metadata existed are
  rebased from the authoritative server pull, after which conditional untick
  and retick writes succeed;
- the pre-existing lost-response regression still proves that exact retry
  reconciliation does not resurrect a tick after a later untick.

The Wellness core suite passed 413 tests with one pre-existing ignored test
(`/home/ubuntu/wellness-core-tests-0180.log`, SHA-256
`4abd969ac5d3dec9eefbffd89cdc84724449f455fbc3e70ac9d54f61370fee55`).
`cargo clippy -p dutiva-core --features wellness --all-targets -- -D warnings`
passed (`/home/ubuntu/clippy-0180.log`, SHA-256
`9faf6fae12ba35a53d59aba5486dc3a2d52caaf3a3a3b6b59fceb96b3dcbc020`). The
Wellness migration contract passed
(`/home/ubuntu/wellness-migration-contract-0180.log`, SHA-256
`c738af4cb3f95c8609f13d9eda7122accbf686d0d6f284b73581026ea1f2ec3b`), and the
migration scanner passed (`/home/ubuntu/migration-scanner-0180.log`,
SHA-256 `fe008aab760eb03ccac7578e2b84665b1b50b0d7f855b17a0c7a8d039435b658`).

## Focused live evidence

`python3 backends/wellness/supabase/tests/member_row_sync_postgrest.py` passed
against disposable loopback-only `postgres:18` and `postgrest/postgrest:v14.1`
(`/home/ubuntu/wellness-tick-conditional-0180-final.log`, SHA-256
`f0ad16900611ce6d8adf4471cbf242c9bdb401c3833e7843faf63fe1642459f6`). The final
evidence included:

- validations 0176 through 0179's journal, record, guide and habit
  conditional-write and real-core same-row conflict evidence;
- the legacy habit-tick last-writer-wins reproduction converging to the
  stale retick with exact state `1|1|3`;
- a timed same-base conditional habit-tick race admitting exactly one write,
  refusing the other as `sync_conflict`, and advancing the authoritative
  absent-state revision;
- direct conditional tick evidence, including exact replay,
  altered-operation `key_conflict`, base-only altered reuse `key_conflict`,
  stale-untick and unknown-base `sync_conflict`, correct-base retick/untick,
  and exact final state `0|4` (authoritatively absent, four successful
  mutation receipts);
- a never-present untick retaining authoritative absent state without a
  physical row;
- an upgraded exact retry replaying a legacy pre-conditional tick receipt;
- direct legacy physical insert/delete evidence maintaining present and
  absent synchronization state;
- the real-core same-row habit-tick probe: gamma's first admitted untick
  remained authoritative, delta's stale retick was rejected and preserved
  pending on its device, and PostgreSQL held exact state `0|0|2` (no physical
  row, authoritative absent state, two successful mutation receipts).

## Mutation evidence

Static mutation rehearsals restored every file byte-identically and failed as
required (`/home/ubuntu/mutations-0180-static.log`, SHA-256
`ba7a469521cf8eeee86263297655475e537f79572a82cc6568d13a0e083c61fb`) for the
server state table, composite key, backfill, legacy trigger, base-bearing
receipt fingerprint, legacy-replay compatibility, semantic revision advance,
conflict refusal, local schema column/version, core base/present fields,
server-revision writeback, visible-pending precedence, adapter base payload
and state fetch, regression contracts, harness race/absent proof, and probe
mode.

A dynamic mutation removed only `"p_base_revision": tick.base_revision` from
the Supabase adapter, causing the real core to choose the legacy unconditional
RPC overload. The live harness failed as required with `mutationrc:1`: gamma's
untick was present immediately after gamma synced, then delta's stale retick
overwrote it and gamma's final pull showed the tick as done. The adapter was
restored byte-identically afterward
(`/home/ubuntu/dynamic-0180-no-base-mutation.log`, SHA-256
`1f2967f0cd3293329d27756178f80b388c8b0a75ebf27b6565004b077adecac1`; restored
adapter SHA-256 `6b750e1bb6310c81bb84f115c7605e5dbe8552ce5fa4e1d00c6bb0052c76721b`).

## Architectural assessment

The conditional-write rule is implemented in PostgreSQL's admission
transaction, not in the harness or either UI. The Rust core only carries the
base the server issued and preserves uncertainty fail-closed. The Flutter and
UniFFI public surfaces did not change, so binding regeneration is not required
for this validation.

Tick state has no member-facing conflict-resolution experience in this slice.
The implemented floor is that the server never silently accepts a stale write
and the device never discards the held local mutation or presents visible
conflicted data as synchronized. A future product decision can choose how the
member compares or resolves those mutations; that decision is separate from
the now-implemented conditional-write prerequisite.

## Boundaries

- This is disposable loopback evidence, not hosted Supabase, production,
  production migration or member-data evidence.
- The four-argument legacy RPC remains admitted during client cutover with
  its historic unconditional behavior. Legacy direct physical writes are
  maintained in the state table, but old clients still cannot provide
  same-row compare-write safety because they do not supply bases. Retiring or
  otherwise hardening those compatibility paths is a rollout decision outside
  this validation; no policy is invented here.
- Exact conflict-resolution UX remains undecided.
- This validation does not claim conditional-write remediation for
  check-ins, day modes or journey switches.
- No hosted AI provider, real member data, production endpoint, merge or
  deployment was involved.

## Additional harness defect found during canonical validation

Two canonical gate runs reached this validation's final browser matrix and
failed only in infrastructure-sensitive browser harness behavior: once in a
WebKit navigation timeout and once in a WebKit recovery-failure semantics
timeout. A diagnostic run then reproduced a third infrastructure failure, a
Firefox process startup segmentation fault before any product page ran, while
all 24 product/browser recovery pairs, all 24 unsupported-setup pairs and all
24 save-retry pairs passed. The root cause was harness classification, not a
product vault regression: fixed short UI/navigation deadlines misclassified
slow WebKit rendering, failure-injection installation was not verified, and a
browser process startup crash was treated as a product failure.

`tool/test_cross_product_browser_recovery.py` now uses explicit 45-second UI
and 60-second navigation bounds, verifies the OPFS/IndexedDB failure-injection
patch immediately after installing it, and retries only a browser process
startup failure once on the same profile. It does not retry or weaken any
product behavior assertion. `tool/ci_static_contracts_test.py` requires those
harness guards. The stabilized matrix passed all five suites in 307.279
seconds: 24/24 confirmed recovery pairs, 9/9 historical partial states,
24/24 unsupported-setup pairs, 3/3 partial-erasure pairs and 24/24 save-retry
pairs (`/home/ubuntu/browser-recovery-stabilized-0180.log`, SHA-256
`87a5d02a8b18264a52b281180fdd96b38234c06fdea6ab95bb88b19e07e7b203`).

## Erasure-boundary defect found by controlled CI

Controlled pipeline 3231167905 reproduced a real erasure-boundary defect that
the local canonical gates had not covered: `backend-scratch-sql: [wellness]`
failed in `erasure_atomic.test.sql` with
`erasure_schema_gap:portal_habit_log_states`. The root cause was that the new
member-keyed synchronization table was admitted to the schema without being
added to `erase_member`'s known-table boundary, lock set, purge and post-delete
verification. The schema-drift guard correctly failed closed, but member
erasure was therefore unavailable on the migrated schema.

The same migration now redefines `erase_member` so
`portal_habit_log_states` is inside the atomic erasure boundary in the same
change that introduces the table. `erasure_atomic.test.sql` now seeds a real
habit tick, proves its synchronization state exists before erasure, and proves
the state is gone afterward. The disposable PostgreSQL scratch migration and
SQL suite passed against the validation-0180 migration chain
(`/home/ubuntu/wellness-sql-erasure-0180isolated.log`, SHA-256
`dc59cd60d822299561b448c0ef48ac41550217ea1208cddf62f0d8259aa9a2c1`). This is
implementation evidence only; production migration and production erasure
verification remain forbidden and outstanding.

## Final tree checks

Canonical `tool/gates.sh` passed (`/home/ubuntu/gates-0180-third.log`, SHA-256
`70af856d5fb27bab3ad8940641b571f451f6817f3aa083e29165e7ebe9d54282`). This
includes the required Rust, Flutter, binding-parity, migration-contract,
static-contract, generated-artifact, accessibility/browser-matrix,
dependency-security and documentation gates. The final browser matrix again
passed all 24 confirmed recovery pairs, 9 historical partial states, 24
unsupported-setup pairs, 3 partial-erasure pairs and 24 save-retry pairs.
