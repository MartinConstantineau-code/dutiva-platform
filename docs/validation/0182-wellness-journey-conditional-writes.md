# Validation 0182: Wellness journey-consent conditional writes

Date: 2026-12-22  
Status: implemented; focused live, regression, mutation and canonical full-gate evidence passed

## Scope

Validation 0181 made check-in content and day modes conditional on independent
server-issued revisions. Wellness's four journey-consent switches had the same
last-writer-wins defect, plus another shared-row split-brain hazard: the four
independent consent decisions are columns on one `portal_members` row. A
single whole-row revision would make unrelated switches conflict falsely;
using no per-part revision allowed a stale choice to overwrite a newer one.
This validation covers the four journey switches (`mood_chart`, `milestones`,
`journal` and `patterns`).

## Reproduction and root cause

The legacy three-argument journey RPC preserves the pre-fix admission contract
during client cutover. The live drill races two independently staged legacy
writes for the same switch. Both are admitted without any base check and both
write durable receipts (`receipts=2`), while the member row can keep only the
later writer's boolean. That is silent last-writer-wins, not conflict evidence.

The root cause was twofold:

1. journey-consent admission carried no authoritative base revision; and
2. the four independent switches needed independent synchronization revisions
   even though they share one member row.

A further implementation defect was reproduced by the focused tests before
completion: holding the store guard in the queue loop deadlocked synchronization.
The queue is now bound before the loop, as the check-in queue already requires.

## Implementation

Server migration
`backends/wellness/supabase/migrations/20261221060000_journey_conditional_writes.sql`
adds `portal_journey_privacy_states`, keyed by member/part, as synchronization
authority. It carries independent `sync_revision` values, is select-only to the
owning member, and is not member-editable consent content. Existing members are
backfilled from their current journey revision, and new member rows receive all
four state rows by trigger.

The migration keeps the three-argument legacy RPC as the client-cutover
compatibility path and adds a four-argument conditional form. The conditional
form:

- accepts `p_base_revision` independently for one switch;
- includes the base revision in the exact-operation receipt fingerprint;
- requires mutation of a known state to match its current server revision;
- raises `sync_conflict` for a stale, unknown or impossible base without
  writing;
- serializes independent operations for the same member/part admission path;
- writes the member-row consent value and synchronization state in one
  transaction;
- returns the admitted part revision;
- preserves legacy fingerprints byte-for-byte for old receipts;
- lets an upgraded client's otherwise identical retry replay a pre-conditional
  legacy receipt, while changing only the base on a new conditional receipt
  remains `key_conflict`;
- maintains per-part state rows transactionally for legacy direct member-row
  writes unless the RPC intentionally suppresses that trigger.

Local migration `core/dutiva-core/src/migrations/0075_journey_server_revisions.sql`
adds independent `server_revision` and `error` columns to encrypted
`journey_privacy` rows. The core now:

- reads each switch's authoritative server revision into its queued mutation;
- sends it through the Supabase adapter as `p_base_revision`;
- requires the returned server `revision`;
- writes accepted server revisions without moving a newer known base backward;
- records `sync_conflict` as a refusal instead of false success;
- fetches member consent columns plus per-part state rows;
- applies server values only to clean parts;
- preserves a held or refused local choice without overwriting or silently
  rebasing it;
- keeps independent parts synchronizing when another part is conflicted.

`core/dutiva-core/examples/wellness_row_sync_probe.rs` gains journey modes so
the live drill can stage and synchronize consent choices through the public
Wellness facade. The PostgREST harness now exercises the conditional RPC
directly: correct close/reopen, exact receipt replay, base-only key-conflict,
stale and unknown-base `sync_conflict`, independent journal/mood-chart writes,
upgraded legacy exact retry, legacy direct-write trigger maintenance, and the
legacy last-writer-wins reproduction.
`tool/ci_static_contracts_test.py` requires the schema, core, adapter,
harness, probe and migration evidence end to end. `docs/wiki/Sync.md` and
`docs/wiki/Store-and-Encryption.md` document the behavior in the same commit.

## Regression evidence

The focused Rust regressions pass:

- `api::tests::a_stale_journey_switch_is_refused_and_another_part_still_syncs`:
  the newer close/reopen sequence remains server truth, the stale close is
  refused without advancing the authoritative revision, the local choice stays
  held on its original base, and an independent journal close still syncs;
- `api::tests::a_lost_journey_consent_response_does_not_reverse_a_later_choice`:
  exact retry reconciliation still does not reverse the later consent choice;
- the pre-existing four-switch embedding/withdrawal narrative still passes.

The Wellness core suite passed 420 tests with one pre-existing ignored test
(`/home/ubuntu/wellness-core-tests-0182-main.log`, SHA-256
`ed8f34debf3d267ca99e4f583436007ff4a6944a3c55ba514a567493dee68e66`).
`cargo clippy -p dutiva-core --features wellness --all-targets -- -D warnings`
passed (`/home/ubuntu/clippy-0182-main.log`, SHA-256
`4250a6a95167034c0af18f1776a664734051ad53a20e5d3bcb568eed02a8bf59`). The
Wellness migration contract passed
(`/home/ubuntu/wellness-migration-contract-0182-main.log`, SHA-256
`81688cea4af3cba822fa7f527c82fa02833641145c7dc2d1519954c89225a358`), and the
migration scanner passed (`/home/ubuntu/migration-scanner-0182-main.log`, SHA-256
`1466fb571e47f0fe58079fca4d1e76a680cdb91c1425d9376dfa8bc557df9897`). The
integrated static-contract suite passed 29/29
(`/home/ubuntu/static-contracts-0182-main.log`, SHA-256
`bb9b9cd35fe815487688f3137174c7e3efb47a49b14e7a4cdbbc94044422ff00`).

## Focused live evidence

`python3 backends/wellness/supabase/tests/member_row_sync_postgrest.py` passed
against disposable loopback-only `postgres:18` and `postgrest/postgrest:v14.1`
(`/home/ubuntu/wellness-journey-conditional-0182-main.log`, SHA-256
`539948d498bdfe03574a041dac2fbaf4fba43a885f5033e07033a540719301c0`).
The final evidence included:

- validations 0176 through 0181's journal, record, guide, habit, tick,
  check-in and day-mode conditional-write and real-core conflict evidence;
- the legacy journey last-writer-wins reproduction admitting both competing
  writes (`receipts=2`);
- direct conditional journey evidence, including exact replay, base-only
  altered reuse `key_conflict`, stale/unknown base `sync_conflict`,
  correct-base close/reopen, independent journal consent admission, and exact
  final state `1|0|2|1` (mood chart open, journal closed, two mood receipts,
  one journal receipt);
- an upgraded exact retry replaying a legacy pre-conditional journey receipt;
- legacy direct member-row writes maintaining per-part synchronization state;
- the real-core journey probe: gamma's admitted close/reopen sequence remained
  authoritative, delta's stale close was preserved locally instead of
  overwriting the server, delta's independent journal close synchronized, and
  PostgreSQL held exact state `1|0|4|1` (mood chart open, journal closed, four
  mood receipts, one journal receipt).

## Product-composition defect found by canonical gates

The first canonical full-gates run exposed an additional implementation defect
outside the Wellness-only composition: `JourneyPrivacyRevisions` and
`ServerJourneyPrivacy` were themselves gated behind `journal`, but their `impl`
blocks were not. Workspace-level Cargo commands masked that through feature
unification; the isolated Invest composition failed with `E0425` in
`tool/check_product_features.sh`. That is exactly the cross-product regression
class this gate exists to catch.

Both implementation blocks now carry the same `journal` feature gate as their
types. The isolated native and WASM product-composition matrix then passed
(`/home/ubuntu/product-features-0182-fix.log`, SHA-256
`37afcaca6a19a89ba61ce80039f63aae0a4fe2adc4c7420a321c9cb2f64d5fe6`,
`featurerc:0`). No product rule moved into a binding or UI.

## Mutation evidence

Static mutation rehearsals restored every file byte-identically and failed as
required (`/home/ubuntu/mutations-0182-static.log`, SHA-256
`b9d6b973eea49d7e7c5b5bfb8937f660f1d71d45e123a1057440ebcd1c5115d6`) for 21
targeted mutations covering the server state table/helper/trigger/receipts,
conflict refusal and column-exact writes, local schema/version, core base and
refusal writeback, adapter base payload/state fetch, regression contracts,
harness proofs, and probe contracts.

A dynamic mutation removed only the journey `p_base_revision` adapter payload,
causing the real core to choose the legacy unconditional RPC overload. The live
harness failed as required with `mutationrc:1`: gamma initially remained open,
then delta's stale close overwrote the server and gamma's final pull was
closed. The adapter was restored byte-identically afterward
(`/home/ubuntu/dynamic-0182-no-base-mutation.log`, SHA-256
`7e71e6c1ad0cfb82feff89b597eef3a98e0cde1c148d9a68229408be81feb77e`; restored
adapter SHA-256 `ea332e811fd8359e602ab39eda923373dfb825a665cd30dd184a9a8a36823c48`).

## Erasure-boundary integration

Validation 0180 exposed the general defect class that a new member-keyed
synchronization table can make erasure fail closed when it is outside
`erase_member`'s atomic boundary. This validation therefore integrates
`portal_journey_privacy_states` in the introducing migration, while preserving
the already-covered habit-tick and check-in state tables. The first fixture
attempt also exposed that the member-row trigger correctly creates all four
journey state rows when the test member is created; the regression now uses
those trigger-generated rows instead of inserting a duplicate manual row. It
proves four state rows exist before erasure and none remain afterward.

The full disposable migration, SQL and concurrency suite passed
(`/home/ubuntu/wellness-sql-erasure-0182-main.log`, SHA-256
`503c6b46b6acbfd1241d8b0c8355fe1d3f77ba03f043cfe2b984f58caac66250`).

## Architectural assessment

The conditional-write rule is implemented in PostgreSQL's admission
transaction, not in the harness or either UI. The Rust core only carries the
base the server issued and preserves uncertainty fail-closed. Independent
revisions match the four independent consent decisions while part-scoped
admission serialization protects their shared member row. The Flutter and
UniFFI public surfaces did not change, so binding regeneration is not required
for this validation.

Journey-consent conflict resolution has no member-facing experience in this
slice. The implemented floor is that the server never silently accepts a stale
choice and the device never discards the held local choice or presents it as
synchronized. Because these are consent switches, that fail-closed floor is
especially important; a future product decision can choose how the member
compares or resolves conflicting choices.

## Boundaries

- This is disposable loopback evidence, not hosted Supabase, production,
  production migration or member-data evidence.
- The three-argument legacy RPC remains admitted during client cutover with
  its historic unconditional behavior. Legacy direct member-row writes are
  maintained in the state table, but old clients still cannot provide
  compare-write safety because they do not supply bases. Retiring or otherwise
  hardening those compatibility paths is a rollout decision outside this
  validation; no policy is invented here.
- Exact conflict-resolution UX remains undecided.
- No hosted AI provider, real member data, production endpoint, merge or
  deployment was involved.

## Final tree checks

Canonical `tool/gates.sh` passed on the final tree
(`/home/ubuntu/gates-0182-second.log`, SHA-256
`66e2696eb4e0e5f4e2e7ff0b72770a54371b0e2e45db83f02fa973c8f5bc4fdf`,
`gatesrc:0`), ending `== all gates passed`. The run included the isolated
native/WASM product-composition matrix, the cross-product Chromium/Firefox/
WebKit recovery matrices, Rust/Flutter/binding/security/backend checks and the
documentation gates.

`dart run tool/check_docs.dart` and `git diff --check` are rerun after this
final documentation section and recorded in the commit evidence.
