# Validation 0183: Wellness legacy-cutover measurement and dormant enforcement

Date: 2026-12-22  
Status: implemented; focused live, mutation, erasure and canonical full-gate evidence passed

## Scope

Validations 0176 through 0182 gave Wellness journal, record, guide, habit,
habit-tick, check-in, day-mode and journey-consent writes server-issued
compare-write revisions. They deliberately left legacy RPC and direct-write
compatibility admitted during client cutover. This validation does **not**
activate a cutoff and does not decide rollout policy. It implements the two
technical prerequisites needed before any authorized rollout decision:

1. measure whether each admitted RPC operation used the legacy or conditional
   contract, and measure admitted legacy direct writes without guessing
   pre-measurement history; and
2. prove a dormant server-side enforcement control that can refuse first-use
   legacy writes while preserving exact receipt reconciliation and conditional
   writes.

The control covers both legacy RPC admission and direct authenticated
member-row writes. Covering only RPCs would leave the real direct PostgREST
write surface open because table privileges and row-level security policies
still exist for old clients.

## Reproduction and root cause

The same disposable live harness still reproduces the underlying defect before
the conditional evidence: two independently staged legacy journey writes are
both admitted and both receive durable receipts (`receipts=2`) while the single
member row can retain only the later boolean. Similar legacy last-writer-wins
reproductions remain in the harness for the other member-row collections. Old
clients cannot supply compare-write bases, and direct table writes do not use
the RPC admission path at all.

The root cause of the remaining cutover risk was not merely that the legacy
RPC existed. It was that the server had no trustworthy operation-contract
measurement and no enforcement point spanning RPC and direct authenticated
table writes.

## Implementation

The first development version edited already-pushed conditional-write
migrations in place. That violated the repository's forward-only migration
rule and was corrected before commit: those migrations remain byte-identical,
and all cutover behavior is in the new forward-only
`backends/wellness/supabase/migrations/20261221070000_legacy_cutover_controls.sql`.

That migration adds nullable `admission_contract` to
`portal_member_sync_operations`, constrained to `legacy` or `conditional`.
Existing rows remain null: the server must not guess which contract produced
receipts written before measurement existed. Because direct table writes have
no operation UUID, it also adds server-only
`portal_member_sync_direct_write_counts` aggregate measurement by member,
collection and write kind. It does not fabricate receipts for non-retryable
direct mutations.

The migration replaces only the thin public RPC wrappers; the already-pushed
implementation functions and exact receipt fingerprints are unchanged. Each
wrapper serializes its operation id, records whether the receipt pre-existed,
marks the transaction as RPC admission before any member-row mutation, delegates
to the unchanged implementation, and labels only a newly written receipt
`legacy` or `conditional`. Exact reconciliation of a pre-measurement receipt
does not rewrite its null contract. Losing the measurement update raises and
rolls the write back rather than silently producing unmeasured new evidence.

The same migration installs `member_sync_legacy_writes_allowed` with default
`true`, preserving current cutover behavior. Missing control state is the
pre-cutover default; malformed or unreadable control state fails closed. When
the control is false:

- first-use legacy RPCs are refused with `sync_upgrade_required`;
- direct authenticated member-row writes are counted as admitted legacy direct
  writes while the control is true, and are refused with
  `sync_upgrade_required` by the row stamp/order/delete triggers and the habit
  delete gate when the control is false;
- conditional writes remain admitted;
- an exact retry of an operation receipt that already exists still reaches the
  implementation, where exact receipt reconciliation returns the original
  result without executing again;
- altered reuse of that operation id remains `key_conflict` rather than a new
  execution.

The wrapper check intentionally looks only for an existing operation id before
legacy admission. It does not execute anything: the implementation still
performs the exact fingerprint check in the same transaction, so exact replay
is reconciliation and altered reuse is refused.

`backends/wellness/supabase/tests/member_row_sync_postgrest.py` now proves the
control end to end against disposable PostgreSQL/PostgREST. `docs/wiki/Sync.md`
documents the measured contracts and dormant behavior in the same commit, and
`tool/ci_static_contracts_test.py` requires the schema, markers, trigger gates,
wrappers and harness evidence.

## Focused live evidence

`python3 backends/wellness/supabase/tests/member_row_sync_postgrest.py` passed
against disposable loopback-only `postgres:18` and `postgrest/postgrest:v14.1`
(`/home/ubuntu/wellness-cutover-conditional-0183-main.log`, SHA-256
`ecddb7327961dedd1631f2a8daaf59fec11524f5da8dd136b9319d5744b561ea`). In addition
to validations 0176 through 0182's conditional-write and real-core conflict
evidence, the cutover drill:

1. wrote a legacy journey operation and receipt while the default control was
   enabled;
2. set `member_sync_legacy_writes_allowed` false inside the disposable database;
3. proved a first-use legacy RPC was refused with `sync_upgrade_required` and
   wrote zero receipts;
4. proved exact retry of the pre-existing legacy operation returned the identical
   receipt;
5. proved a correct-base conditional write remained admitted;
6. proved a direct authenticated `PATCH portal_members` was refused with
   `sync_upgrade_required`;
7. restored the control to true; and
8. measured exact operation contracts and direct writes. The focused evidence
   printed `contracts=34/33/0 blocked=0 direct=1/1`: legacy/conditional/null
   receipt contracts, zero receipts for the blocked operation, one admitted
   direct member-row update before enforcement, and no additional direct count
   from the conditional RPC write or the refused direct write.

The Wellness migration contract passed
(`/home/ubuntu/wellness-migration-contract-0183-main.log`, SHA-256
`2dae32318c0aeb9e1d270ee0d33de5859a00735beda462e66f9d7ed6acad3279`), and the
migration scanner passed (`/home/ubuntu/migration-scanner-0183-main.log`, SHA-256
`1466fb571e47f0fe58079fca4d1e76a680cdb91c1425d9376dfa8bc557df9897`). The targeted
static cutover contract passed (`/home/ubuntu/static-contracts-0183-main.log`,
SHA-256 `851567b1b6dcf37217891eaf4fe54d9c07159678b4c2685eaf0743178003f7e1`).

## Mutation evidence

Static mutation rehearsals restored every file byte-identically and failed as
required (`/home/ubuntu/mutations-0183-forwardonly-second.log`, SHA-256
`278f794a58858a0e753f8a314ffdd7b212b5845ffda7c91bdf75b8273525e93d`) for 29
targeted mutations covering contract measurement, direct-write measurement
schema/helper/trigger calls, the fail-closed helper, every direct-write
trigger gate class, exact-receipt preservation, RPC wrappers, one direct-write refusal, one measured insert, one
RPC admission marker, and every new live-harness cutover assertion.

A dynamic mutation changed only the enforcement helper's normal control read
to admit legacy writes even after the control was set false. The live
disposable harness failed as required with `mutationrc:1`: the first-use legacy
RPC returned HTTP 200 instead of `sync_upgrade_required`. The migration was
restored byte-identically
(`/home/ubuntu/dynamic-0183-forwardonly-enforcement-mutation.log`, SHA-256
`8596ee1001c98901b4da58563c1321cd9fc2d5088c402ce03191ac0b836d9b27`; restored
migration SHA-256 `3194047aa2abbf71f6740a2c7816b4beb0d80bebb2e677e64320f6496f63844e`).

## Erasure integration evidence

The cumulative conditional-write migrations also carry the erasure-boundary
corrections for habit-tick, check-in and journey synchronization state, plus
the member-keyed direct-write measurement table. The full disposable
migration, SQL and concurrency suite passed on the final cutover migration
chain, including explicit pre/post-erasure assertions for those state tables
(`/home/ubuntu/wellness-sql-erasure-0183-main.log`, SHA-256
`91fa951689dcd47d00659e3a8f0dfce0fe76f96d75d93c86c24832c79b0b2fd6`). Because
the measurement table is member-keyed synchronization metadata, it is inside
that erasure boundary in the same migration chain.

## Architectural assessment

The measurement and enforcement rules are in PostgreSQL's admission/mutation
path, not in a client or harness. Direct table writes remain possible only
while the server control is true; when the control is false, the triggers close
that bypass rather than relying on clients to choose the RPC. Exact receipt
reconciliation remains stronger than the cutoff because retrying a write that
the server already admitted must never execute it again.

This is still not a complete old-client migration or conflict-resolution
product design. It supplies measurement and a validated enforcement mechanism
that an authorized rollout can use later.

## Boundaries

- The control remains true in this validation; no legacy cutoff was activated.
- This is disposable loopback evidence, not hosted Supabase, production,
  production migration or member-data evidence.
- No policy decision about when legacy clients may be refused was invented.
- Exact member-facing conflict-resolution UX remains undecided.
- No hosted AI provider, real member data, production endpoint, merge or
  deployment was involved.

## Final tree checks

Canonical `tool/gates.sh` passed on the final integrated tree
(`/home/ubuntu/gates-0183.log`, SHA-256
`ed6bdbc0772c516a8dfa2bd624f0005aa3f6b32e6c27fa5d484f18d6153734eb`), ending
`== all gates passed` and `gatesrc:0`. The final documentation check reported
`check_docs: clean (348 Markdown files)`, and `git diff --check` was clean.
