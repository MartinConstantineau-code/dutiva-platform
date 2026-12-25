# Validation 0181: Wellness check-in and day-mode conditional writes

Date: 2026-12-21  
Status: implemented; focused live, regression and mutation evidence passed; canonical full gates pending

## Scope

Validation 0180 made habit ticks conditional on server-issued revisions.
Wellness check-ins and day modes had the same last-writer-wins defect, plus a
shared-row split-brain hazard: both facts are stored on one physical
`portal_checkins` row, but they are independent member decisions. Revising the
whole row for either fact would make unrelated same-day edits conflict falsely;
using the physical row alone would also lose authoritative absent-mode state
when a mode-only row is cleaned up. This validation covers check-in content and
day-mode conditional writes. Journey switches remain a separate slice.

## Reproduction and root cause

The legacy check-in and day-mode RPCs preserve the pre-fix admission contracts
during client cutover. The final live drill reproduces the original check-in
defect directly with the legacy content RPC: after an initial write, two
independently staged competing edits are raced and both are admitted without
any base check. PostgreSQL therefore keeps only one physical row while recording
exact state `1|3` (one physical row and three successful mutation receipts),
with no conflict evidence for the overwritten edit. That is last-writer-wins,
not reconciliation.

The root cause was threefold:

1. neither content nor mode admission carried an authoritative base revision;
2. content and mode needed independent revisions even though they can share a
   physical row; and
3. after a mode-only physical row is removed, there was no durable per-key
   absent-mode state against which a later set or clear could be compared.

## Implementation

Server migration
`backends/wellness/supabase/migrations/20261221050000_checkin_conditional_writes.sql`
adds `portal_checkin_sync_states`, keyed by member/day, as synchronization
authority. It carries independent `content_revision` and `mode_revision`
columns, is select-only to the owning member, and is not member-editable
content. Existing rows are backfilled best-effort from the presence of
check-in content and a non-null day mode.

The migration keeps the legacy seven-argument content and three-argument mode
RPCs as client-cutover compatibility paths and adds conditional eight-argument
content and four-argument mode forms. The conditional forms:

- accept `p_base_revision` independently for their column group;
- include the base revision in the exact-operation receipt fingerprint;
- write a previously unknown content or mode state only with no base;
- require mutation of a known state to match that group's current server
  revision;
- raise `sync_conflict` for a stale, unknown or impossible base without
  writing;
- serialize independent operations for the same physical member/day row while
  keeping content and mode revision progression independent;
- return the admitted group revision;
- preserve legacy fingerprints byte-for-byte for old receipts;
- let an upgraded client's otherwise identical retry replay a pre-conditional
  legacy receipt, while changing only the base on a new conditional receipt
  remains `key_conflict`;
- maintain state rows transactionally for legacy direct physical
  inserts/updates/deletes unless the RPC intentionally suppresses that trigger;
- retain authoritative absent-mode state even when the physical mode-only row
  is removed.

Local migration `core/dutiva-core/src/migrations/0074_checkin_server_revisions.sql`
adds `checkin_sync_states` with independent content and mode server revisions
and adds `mode_error` to encrypted check-in rows. The core now:

- reads content and mode authoritative server revisions independently into
  their push operations;
- sends each base through the Supabase adapter as `p_base_revision`;
- requires the returned server `revision` for both groups;
- writes returned content and mode revisions independently on exact accepted
  local revisions;
- fetches physical rows plus state rows, including state-only absent modes;
- preserves held local content and mode groups independently during pull;
- does not rebase a state row whose corresponding local mutation is held;
- retains `checkin_sync_states` when a physical row is pruned or absent, so
  absent-mode authority survives;
- marks stale content writes `sync_conflict` and stale mode writes in
  `mode_error`, rather than treating a mode refusal as success;
- presents a refused content or mode mutation as visibly pending until the
  member chooses again.

`core/dutiva-core/examples/wellness_row_sync_probe.rs` gains check-in and mode
modes so the live drill can set/edit content, set/clear modes and inspect state
through the public Wellness facade. The PostgREST harness now exercises the
conditional RPCs directly: correct create/exact replay/base-only key-conflict,
independent content and mode revisions, stale and unknown-base `sync_conflict`,
correct-base content and mode writes, mode-only absent authority, upgraded
legacy exact retry, direct-write state maintenance, and timed same-base races.
`tool/ci_static_contracts_test.py` requires the schema, core, adapter,
harness, probe and migration evidence end to end. `docs/wiki/Sync.md` and
`docs/wiki/Store-and-Encryption.md` document the behavior in the same commit.

## Regression evidence

The focused Rust regressions pass:

- `api::tests::independent_checkin_content_and_day_mode_writes_do_not_conflict`:
  changing content and mode on the same day does not create a false conflict;
- `api::tests::a_stale_checkin_content_edit_is_refused_without_overwriting_the_server`:
  a stale content edit is refused and the first admitted content remains server
  truth;
- `api::tests::a_stale_day_mode_edit_is_refused_without_false_success`:
  a stale mode edit is refused truthfully rather than marked synced;
- `checkin::tests::a_refused_mode_stays_visibly_pending_until_the_member_picks_again`:
  mode refusal remains visible until a new member choice;
- `checkin::tests::state_only_pull_keeps_the_authoritative_mode_base`:
  absent-mode authority survives without a physical row;
- `checkin::tests::a_held_checkin_content_edit_is_not_rebased_or_overwritten`:
  a held local content edit is not overwritten or silently rebased by pull.

The Wellness core suite passed 419 tests with one pre-existing ignored test
(`/home/ubuntu/wellness-core-tests-0181-main.log`, SHA-256 `e449d2faf75fa8545092e4e2155b72d8c3bf17f28ea7b9ad63ff67b40139e32f`).
`cargo clippy -p dutiva-core --features wellness --all-targets -- -D warnings`
passed (`/home/ubuntu/clippy-0181-first.log`, SHA-256 `e6453ced33b128c767f647175759783baa8927191d97b80ca55ba2a7828963bf`). The
Wellness migration contract passed
(`/home/ubuntu/wellness-migration-contract-0181-main.log`, SHA-256
`5e445d6ecc238616855ca720d8cfb7de83a0f9a45dd98f2f3cd6de839356dcc3`), and the
migration scanner passed (`/home/ubuntu/migration-scanner-0181-main.log`, SHA-256
`1d007a1fd592d5df161a195087fcc23ae18b5adbd4c6438144369d983a99e618`).

## Focused live evidence

`python3 backends/wellness/supabase/tests/member_row_sync_postgrest.py` passed
against disposable loopback-only `postgres:18` and `postgrest/postgrest:v14.1`
(`/home/ubuntu/wellness-checkin-conditional-0181-main.log`, SHA-256
`3b182c23032c04cedef9146b1dfad6be01cd8bd3c4746c6e19d113272a9b42e5`).
The final evidence included:

- validations 0176 through 0180's journal, record, guide, habit and tick
  conditional-write and real-core same-row conflict evidence;
- the legacy check-in last-writer-wins reproduction converging silently to the
  stale edit;
- direct conditional check-in evidence, including exact replay,
  base-only altered reuse `key_conflict`, stale/unknown base `sync_conflict`,
  correct-base updates, and exact authoritative content/mode state;
- independent content and mode revisions on one shared day without false
  conflicts;
- a mode-only clear retaining authoritative absent-mode state after the
  physical row is absent;
- an upgraded exact retry replaying a legacy pre-conditional content receipt;
- direct legacy physical writes maintaining state rows;
- real-core independent content/mode evidence through the public Wellness
  facade;
- real-core same-row check-in conflict evidence in which the first admitted
  edit remained authoritative and the stale edit was preserved pending;
- real-core same-row day-mode conflict evidence in which the first admitted
  mode remained authoritative and the stale mode edit was preserved pending.

## Mutation evidence

Static mutation rehearsals restored every file byte-identically and failed as
required (`/home/ubuntu/mutations-0181-static.log`, SHA-256 `96b9a8bc22b8b9ade56d00b46be82f08a401f492f0c292f625b75137f340f596`) for 23
targeted mutations covering the server state table/helpers/trigger/receipts,
conflict refusal, local schema/version, core state representation/writeback,
visible pending behavior, adapter base payloads/state fetch, regression
contracts, harness proofs, and probe mode contracts.

A dynamic mutation removed only the content and mode `p_base_revision` adapter
payloads, causing the real core to choose the legacy unconditional RPC
overloads. The live harness failed as required because stale edits overwrote
admitted state, and the adapter was restored byte-identically afterward
(`/home/ubuntu/dynamic-0181-no-base-mutation.log`, SHA-256
`d27f378ccf5481ecf9249ba0b0f83132f26be7e3c7a6dd2ff19e48c8d073acb2`; restored
adapter SHA-256 `fd2dafd8512172114811cda1ee70a0817cd029e47597bb79556572b138611494`).

## Cross-product Remote implementor defect found by canonical gates

The first canonical gate run reproduced an integration defect that the
Wellness-only focused evidence had missed: changing `Remote::push_checkin` to
return a server revision and `Remote::fetch_checkins` to return synchronization
states left the offline and product test implementors in `offline.rs`,
`careers.rs`, `hr_work.rs`, `ops.rs`, `press.rs`, `sentinel_tests.rs`,
`trades.rs` and `shelf.rs` on the old trait signatures. The root cause was
incomplete validation coverage, not a product behavior conflict: the focused
clippy command compiled only the Wellness feature composition, while canonical
`cargo clippy --all-targets` compiles the cross-product implementors.

All implementors now carry the same contract. Invest's fake preserves its
pre-existing empty-check-in test behavior with a tuple of empty rows/states;
no product rules moved into a binding or UI. `tool/ci_static_contracts_test.py`
requires every implementor to expose the revision/state contract, and
`cargo clippy -p dutiva-core --all-features --all-targets -- -D warnings`
passed (`/home/ubuntu/checkin-allfeatures-clippy-second.log`, SHA-256
`57c00c46d4be0857d2485ce54d664536a1fae40b9afa3fc97fe53bba2b26ccff`).

## Browser-matrix harness defect found by canonical gates

The third canonical gate run reached the compiled-shell matrix and failed only
in WebKit/Library save-retry setup: the first `/app/` navigation did not reach
`domcontentloaded` within 60 seconds, before any product behavior assertion
ran. The other 23 save-retry pairs and every recovery, historical-partial,
unsupported-setup and partial-erasure pair passed. A focused diagnostic then
showed ten fresh WebKit/Library navigations completing in about 0.1 seconds
each (`/home/ubuntu/webkit-library-nav-diagnostic.log`, SHA-256
`daf1673c7484c055e8eaeb24a686f9dca0122b1c062c60898662fd142fd89acc`), while a
reused-context navigation-only sequence also passed 24/24
(`/home/ubuntu/webkit-reused-context-nav-diagnostic.log`, SHA-256
`7103b45b3ad183c8d41a668e30a619a28df38662b98cbed29efdf2a5955bcb93`). The
precise WebKit-internal cause is not proven; the verified boundary is that the
failure preceded product code and the harness was reusing one long-lived
browser process/profile across eight independently distributed, heavyweight
compiled product shells. That reuse is artificial harness state and is not how
the isolated products are used.

The save-retry matrix now gives every product its own browser process/profile
while preserving the same product-profile reopen needed for byte-for-byte
durable-vault evidence. It does not retry or weaken any product assertion.
`tool/ci_static_contracts_test.py` requires that isolation. The complete
cross-product matrix then passed with 24/24 save-retry coverage,
9/9 historical-partial coverage, 24/24 unsupported-setup coverage and 3/3
partial-erasure coverage (`/home/ubuntu/browser-recovery-isolated-contexts-0181.log`,
SHA-256 `3c6582cf096c0989aa408785d48028607589956fbd38389a5304364553e3fb0b`,
`matrixrc:0`).

## Browser-process startup boundary

The fourth canonical gate run then failed earlier in Invest's browser preview
matrix: Firefox segfaulted while Playwright was launching its disposable
browser process, before `about:blank` or any product page existed. Five focused
fresh Firefox process launches then passed
(`/home/ubuntu/firefox-launch-diagnostic-0181.log`, SHA-256
`c8fdf973c4cb76502297bcb8ad059b96793b444ead7f2e8cfb6682aa125367bf`). This is
the same browser-process startup infrastructure class already proven in the
cross-product matrix, but the retry boundary existed only in that one harness.

The startup retry is now in shared `tool/browser_test_support.py` and is used
by the Invest preview/signed-export/vault, Library runtime, cross-product
isolation and cross-product recovery harnesses. It retries only a process
launch failure once on the same disposable profile; it does not retry page
navigation or any assertion inside product code. The focused Invest preview
matrix passed after the correction
(`/home/ubuntu/invest-copyable-startup-retry-0181.log`, SHA-256
`479fb059f5a01ca56502aacd913426611b6535bfa14ff3e9de02dd2466263e29`, `rc:0`).
`tool/ci_static_contracts_test.py` requires the shared boundary in every
harness using persistent browser profiles. The complete static suite passed
(`/home/ubuntu/static-contracts-0181-browserstartup.log`, SHA-256
`3d6143c42b1e46024389fbfa712a530597bdf6dbf7ba9549ac96ed9bf822c4b9`); the focused
Invest vault and cross-product isolation harnesses also passed
(`/home/ubuntu/browser-vault-startup-support-0181.log`, SHA-256
`7f2bfe5f2761e67928c992d82fe3497202062b068b58942169d9c2049f034114`;
`/home/ubuntu/browser-isolation-startup-support-0181.log`, SHA-256
`a34124760ad05eaa611a157de264570e5f526caa988cbedbfaebc9a2396aeb12`).

## Erasure-boundary integration

Controlled CI for validation 0180 exposed the general defect class that a new
member-keyed synchronization table can make erasure fail closed when it is not
inside `erase_member`'s atomic boundary. This validation therefore integrates
`portal_checkin_sync_states` into that boundary in the introducing migration
rather than waiting for the same failure. The final erasure function also keeps
validation 0180's habit-tick state inside the boundary. The scratch PostgreSQL
suite now seeds both kinds of synchronization state, proves they exist before
erasure, and proves they are gone afterward. The full disposable migration,
SQL and concurrency suite passed
(`/home/ubuntu/wellness-sql-erasure-0181.log`, SHA-256
`4ffc7a951bcf4c9aa2d219c040ac302dbdde61951fb121ecf64e513bd17d990e`).

## Architectural assessment

The conditional-write rule is implemented in PostgreSQL's admission
transaction, not in the harness or either UI. The Rust core only carries the
base the server issued and preserves uncertainty fail-closed. Independent
revisions match the independent member decisions while a shared row lock
protects the physical row when both representations meet. The Flutter and
UniFFI public surfaces did not change, so binding regeneration is not required
for this validation.

Check-in content and day mode have no member-facing conflict-resolution
experience in this slice. The implemented floor is that the server never
silently accepts a stale write and the device never discards the held local
mutation or presents visible conflicted data as synchronized. A future product
decision can choose how the member compares or resolves those mutations; that
decision is separate from the now-implemented conditional-write prerequisite.

## Boundaries

- This is disposable loopback evidence, not hosted Supabase, production,
  production migration or member-data evidence.
- The legacy content and mode RPCs remain admitted during client cutover with
  their historic unconditional behavior. Legacy direct physical writes are
  maintained in the state table, but old clients still cannot provide same-row
  compare-write safety because they do not supply bases. Retiring or otherwise
  hardening those compatibility paths is a rollout decision outside this
  validation; no policy is invented here.
- Exact conflict-resolution UX remains undecided.
- This validation does not claim conditional-write remediation for journey
  switches.
- No hosted AI provider, real member data, production endpoint, merge or
  deployment was involved.

## Final tree checks

Canonical `tool/gates.sh` passed on the final tree
(`/home/ubuntu/gates-0181-fifth.log`, SHA-256
`f08881bfc6222fcbed23a6b531a6932e3ef9a0fd0342d954692e6c72e5d5a4f0`,
`gatesrc:0`), including 24/24 save-retry browser coverage and ending
`== all gates passed`.

`dart run tool/check_docs.dart` and `git diff --check` are rerun after this
final documentation section and recorded in the commit evidence.
