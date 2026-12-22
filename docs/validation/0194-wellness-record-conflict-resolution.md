# Validation 0194: Wellness record conflict resolution evidence

Date: 2026-12-22
Status: implemented; canonical gates passed, controlled CI pending

## Scope

This validation covers the technical prerequisites for resolving a Wellness
record compare-write conflict without inventing the member-facing resolution
UX. It proves that the authoritative server row is preserved beside a
conflicted local record mutation, that accepting that copy reconciles locally
without a network mutation, and that deliberately keeping the local mutation
rebases it as a new operation. It is not a production migration, a server
schema change, a member-facing resolution design, or authorization to merge,
deploy or activate any cutoff.

## Reproduction

Validation 0177 established the failure state: a stale offline record delete
was correctly refused as `sync_conflict`, but the encrypted local row had no
device-local copy of the authoritative server row and the public core had no
resolution primitive. Before this correction the pre-fix tree contained no
`record_use_server_row`, no `record_keep_local_row`, no record
`server_copy_read` schema/source surface, no migration 0077 and no probe
resolution mode:

`/home/ubuntu/record-resolution-prefix.log`
SHA-256: `b71cdb22587e2a208c078150b5c85ce00e21de9e41cdf543f2d022639fa17fab`

Prepared implementation patch:

`/home/ubuntu/record-resolution-0194.patch`
SHA-256: `f56096ca0384eeb9495bbc4fe23a5084b4167268d92b5e589ff697bf51dfaec3`

## Root cause

The conditional-write fix correctly stopped silent last-writer-wins, but the
record pull used `ON CONFLICT DO NOTHING` for a held row and kept no separate
authoritative copy. A device therefore knew that its mutation was refused
without having the server facts needed for explicit resolution. There was no
core operation for the two mechanically distinct outcomes: accepting the
server's admitted state or deliberately rebasing the local mutation.

## Correction

Migration 0077 adds device-local record shadow columns and a read marker. The
marker distinguishes “the post-conflict pull proved the server has no row”
from “the server state has not been read since the refusal”.

The pull now keeps the authoritative row beside a conflicted local record
row. The shadow never appears as a second record item and is never written
back implicitly. For `event` rows, the shadow intentionally records the exact
authoritative admitted server state even when the milestones gate affected
`mira_shared`; whether and how that distinction should be presented to a
member remains part of the undecided member-facing UX. No UX decision is made
here.

The public Wellness facade now exposes two primitives through both binding
surfaces:

- `record_use_server_row` accepts the authoritative copy last read, or the
  server's deletion of it, without making a network mutation;
- `record_keep_local_row` reapplies the visible local mutation over the
  authoritative revision last read, increments the local revision and mints a
  new operation id.

A conflicted delete whose server copy is already absent resolves locally as
the same end state rather than retrying an impossible compare-delete. An edit
made while the conflict is unresolved still does not clear the conflict or
pretend the base was repaired.

Strict clippy exposed one integration defect in the first implementation:
adding shadow capture made `apply_items` exceed the repository's 100-line
function limit. The capture is now a separately named helper rather than an
allowed lint exception. Final strict clippy evidence:

`/home/ubuntu/record-clippy.log`
SHA-256: `234c6b3e71747f5883879083f1a9f131725a351b3cd1db4bbb8e476ee638cc36`

## Regression evidence

Focused real-repository core tests:

`/home/ubuntu/record-focused-real.log`
SHA-256: `f9ba9f06c5368819fdcb9b5211b4df5c843198066c260bdc4bb2af0f105fafe8`

Both tests pass. One proves the shadow copy is captured and accepting it
restores the authoritative row with no pending state or error; the other
proves the conflicted local choice remains pending until
`record_keep_local_row` rebases it, mints a new operation id and syncs that
choice.

Static contract evidence:

`/home/ubuntu/record-static-real.log`
SHA-256: `527db91590c9dcbafb82f5d3023bb3bc84185d4a0e4900a7b42d5e24fe9b4ed8`

The focused static contract passes, requiring the migration/schema pair,
shadow capture, public facade methods, both binding surfaces, generated
Dart/Kotlin/Swift clients, probe modes and live-harness assertions.

Mutation evidence:

`/home/ubuntu/record-resolution-mutations.log`
SHA-256: `d84796f74a59d029a4830b2a1dc9dd442b211fae23aa6ea5b6a30ad441e2b354`

All four targeted mutations were detected and restored: omitting the shadow
read marker, leaving the refusal marked after use-server, failing to create a
new local revision for keep-local, and reusing the refused operation identity.

Live disposable PostgreSQL/PostgREST evidence:

`/home/ubuntu/record-resolution-live-postgrest.log`
SHA-256: `74add9701bc55ced3ee459635ed2fd51b312acab3a0bb0cd2102837ef89dfe2c`

The monolithic real-core harness passed. Its record-specific output proves:

- use-server reconciled the stale local delete to the authoritative shared row
  with exact state `use=1|2|0` (row present, two admitted receipts, no
  tombstone) and no extra network mutation;
- keep-local rebased a fresh conflicted delete, the next sync admitted exactly
  one deletion, both devices converged absent, and exact state was
  `keep=0|3|1` (row absent, three admitted receipts, one tombstone).

Binding evidence:

- Flutter bridge regeneration: `/home/ubuntu/record-frb-generation.log`,
  SHA-256 `e31dc54e96ec813091efc751a115d2fcc5d483c9ad22419ce11b8762846af1ac`.
- UniFFI regeneration: `/home/ubuntu/record-uniffi-generation.log`,
  SHA-256 `14474ae0aa44b6abb43d127809f7fbe17d3c1f0c3679c1c9ca65ab3de2b42bd8`.
- Kotlin/JVM: `/home/ubuntu/record-kotlin-test.log`, SHA-256
  `c1b0aa52a2f29cc2a09a4bcf7123509bd0910a1f45de6bbdda2a3bade9be5824`; 33
  tests, zero failures/errors. The first attempt only lacked `JAVA_HOME` in
  the invoking environment and never reached compilation; the corrected run
  is the evidence above.
- Swift: `/home/ubuntu/record-swift-test.log`, SHA-256
  `d74fcfec5b6e5417957b4fb5b126dc7afc75b3008a0737c3c837283a6b0a50bf`; all
  core and design-token tests pass.

## Full gates

Canonical `tool/gates.sh` passed in the real repository:

`/home/ubuntu/gates-0194.log`
SHA-256: `550a117a1ab4845cab0fc349abc1e949da0e284a514072ca15043f39c734b37e`

The log ends with `linux native runtime: passed` and `all gates passed`.

Documentation validation after adding this record and the synchronized wiki
rows passed clean across 359 Markdown files:

`/home/ubuntu/docs-0194.log`
SHA-256: `2c5f313da1f2c02f846547d701a45f6701bb3e1b6c6fa9d9862d5d26e7637427`

## Boundaries

This is device-local encrypted-vault and disposable PostgreSQL/PostgREST
integration evidence. It is not physical-device evidence, not production
deployment evidence, not a production migration, and not member-facing
resolution UX. The exact member-facing Wellness conflict-resolution design
remains undecided and must not be inferred from these primitives. No merge or
deployment is authorized.
