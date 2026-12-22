# Validation 0197: Wellness guide conflict resolution evidence

Date: 2026-12-22
Status: implemented; validation passed

## Scope

This validation covers the technical prerequisites for resolving a Wellness
field-guide compare-write conflict without inventing the member-facing
resolution UX. It proves that the authoritative server line is preserved
beside a conflicted local line mutation, that accepting that copy reconciles
locally without a network mutation, and that deliberately keeping the local
mutation rebases it as a new operation. It also covers the guide-specific case
where the authoritative server line is archived: the client fetches that row
only for currently conflicted ids instead of turning ordinary pulls into an
unbounded archive scan.

This is not a production migration, a server schema change, member-facing
resolution UX, contextual hard-day/day-mode/pause presentation design, or
authorization to merge, deploy or activate any cutoff.

## Reproduction

Validation 0178 established the failure state: a stale offline guide mutation
was correctly refused as `sync_conflict`, but the encrypted local row had no
device-local copy of the authoritative server line and the public core had no
resolution primitive. Before this correction the pre-fix tree contained no
`guide_use_server_line`, no `guide_keep_local_line`, no guide
`server_copy_read` schema/source surface, no migration 0078 and no probe
resolution mode:

`/home/ubuntu/guide-resolution-prefix.log`
SHA-256: `70f186b792b646a54a3c60eddb0e362942f5b9dfacde9c2cf2d3de188d3ba011`

Prepared implementation patch, excluding this validation record:

`/home/ubuntu/guide-resolution-0197.patch`
SHA-256: `e7d02895255174ad1956ae0f7c5a521e4b6418f8374f48506c49c234a91d0c25`

## Root cause

The conditional-write fix correctly stopped silent last-writer-wins, but the
guide pull kept no separate authoritative copy. A device therefore knew that
its mutation was refused without having the server facts needed for explicit
resolution. Ordinary guide pulls also read only live rows, so an authoritative
archive was invisible precisely when it was needed as resolution evidence.
There was no core operation for the two mechanically distinct outcomes:
accepting the server's admitted state or deliberately rebasing the local
mutation.

## Correction

Migration 0078 adds device-local guide shadow columns and a read marker. The
marker distinguishes “the post-conflict pull proved the server has no row”
from “the server state has not been read since the refusal”.

The pull now keeps the authoritative row beside a conflicted local guide row.
The shadow never appears as a second guide line and is never written back
implicitly. The guide fetch still reads every live row; it additionally reads
archived rows only for locally conflicted ids. The remote query admits only
36-character hexadecimal-and-hyphen ids, so the dynamic `id.in` filter cannot
become query text.

The public Wellness facade now exposes two primitives through both binding
surfaces:

- `guide_use_server_line` accepts the authoritative copy last read, or the
  server's archive/absence of it, without making a network mutation;
- `guide_keep_local_line` reapplies the conflicted local mutation over the
  authoritative revision last read, increments the local revision and mints a
  new operation id.

A conflicted archive whose server copy is already archived or absent resolves
locally as the same end state rather than retrying an impossible
compare-delete. A body edit made while the conflict is unresolved still does
not clear the conflict or pretend the base was repaired.

Validation exposed one integration defect before the successful live run:
migration 0078 was registered but `SCHEMA_VERSION` remained 77, so reopening
an encrypted vault written by the new migration failed closed with
`schema_newer_than_app`. The schema version is now 78. The focused migration
regression passes:

`/home/ubuntu/guide-resolution-migration-test.log`
SHA-256: `6b30fe2d4699ffb738893bf1c2ffcc075648acd4872e09911c2b696ce3dea420`

Strict formatting and clippy evidence:

`/home/ubuntu/guide-resolution-clippy.log`
SHA-256: `444a846c6aef7767afe08004193f0c2e3d489c3e4cf793810cdaa23116885db3`

## Regression evidence

Focused real-repository guide tests pass 21/21, including all four new
resolution regressions:

`/home/ubuntu/guide-resolution-focused-test.log`
SHA-256: `b7d332bed6401bf89c93c2971214461450b95734e9f5731752071c879b437841`

They prove that the shadow copy is captured, accepting it restores the
authoritative line with no pending state or error, a further conflicted edit
remains marked until explicit resolution, keep-local mints a new operation id
on the exact server base, an archived authoritative line is resolution
evidence rather than invisible absence, a conflicted local archive can be
rebased deliberately without making the archived line visible again, and
matching archives on both sides resolve locally without another network
mutation.

Static contract evidence:

`/home/ubuntu/guide-resolution-static.log`
SHA-256: `774d1086a37de6d8b9e2865f12621648cb23ee1c9a1e8f5919ee23e907dcf70c`

The focused static contract passes, requiring the migration/schema pair,
shadow capture, targeted archived-row fetch, public facade methods, both
binding surfaces, generated Dart/Kotlin/Swift clients, probe modes and
live-harness assertions.

The first all-static run exposed one integration omission caused by the schema
correction: six earlier migration contracts still pinned the global schema
version at 77. Those assertions now pin the correct current version, 78. The
corrected all-static suite passes 40/40:

`/home/ubuntu/guide-resolution-static-all.log`
SHA-256: `58fea1b1ef841b92a0a0643352b6b88f88d2e82f54b94e0992e6de2f85c64935`

Mutation evidence:

`/home/ubuntu/guide-resolution-mutations.log`
SHA-256: `0c97bd5649d1b3665e6454cd40b2a4cbb6e72445c2ee0f138762921a95326731`

All six targeted mutations were detected and restored: omitting the shadow
read marker, leaving the refusal marked after use-server, failing to create a
new local revision for keep-local, reusing the refused operation identity,
dropping conflicted archived rows from the fetch, and removing the
matching-archive no-network resolution branch.

Live disposable PostgreSQL/PostgREST evidence:

`/home/ubuntu/guide-resolution-live-postgrest.log`
SHA-256: `694b841cabc12924589aa77cbb9858574adeed7339e828ee0317b632db8164c8`

The monolithic real-core harness passed. Its guide-specific output proves:

- use-server reconciled the visible conflict to the first admitted guide edit
  with exact state `1|2` and no extra network mutation;
- keep-local rebased a fresh conflicted edit, the next sync admitted it, and
  exact state was `1|3`;
- keep-local over an archived authoritative line used the targeted archived
  row's exact server revision, resynchronized the deliberate local edit, and
  exact state was `1|3`;
- keep-local over a conflicted local archive rebased that archive as a new
  operation, the next sync archived the authoritative row, the archived line
  stayed out of the public guide, and exact state was `1|3`;
- when both sides archived the same line, use-server removed the local hidden
  row, a subsequent synchronization made no network mutation, and exact state
  was `1|2`.

Binding evidence:

- Flutter bridge regeneration: `/home/ubuntu/guide-resolution-frb.log`,
  SHA-256 `847c7224325eb4677a7e9920f228fa9d311933b2315fe3c5c1ff5c3630095f3d`.
- UniFFI regeneration: `/home/ubuntu/guide-resolution-uniffi-regenerate.log`,
  SHA-256 `f7844677af8a1b1e26571d18e442bdd16e8735da36d30f74019d37723d0e427e`.
- Kotlin/JVM: `/home/ubuntu/guide-resolution-kotlin-test.log`, SHA-256
  `f807c1f972506fa611fe8a32c5ad76ae5d440607919d1ba8c545c48745a1a243`; 33
  tests, zero failures/errors.
- Swift: `/home/ubuntu/guide-resolution-swift-test.log`, SHA-256
  `79eb0fa3ada10b3d893cfc13615e22dc90d906845e2b6aae270d113b26907419`; 33
  core tests plus six design-token tests pass.

## Full gates

Canonical `tool/gates.sh` passed in this working tree, ending `== all gates
passed` with rc 0:

`/home/ubuntu/gates-0197.log`
SHA-256: `db1a9cabe11d299a49ad2358b93f850010ab2993cab86192df340345da1310e3`

Documentation validation passed clean across 362 Markdown files:

`/home/ubuntu/docs-0197.log`
SHA-256: `bd9d9945bb0183dfe43ee55023dac47d05ee1d30ea440f87d7bce55b94e2d3ff`

## Boundaries

This is device-local encrypted-vault and disposable PostgreSQL/PostgREST
integration evidence. It is not physical-device evidence, not production
deployment evidence, not a production migration, and not member-facing
resolution UX. The exact member-facing Wellness conflict-resolution design
remains undecided and must not be inferred from these primitives. Contextual
flattened uses of guide lines in hard-day, day-mode and pause surfaces are not
covered by this validation. No merge or deployment is authorized.
