# Validation 0192: Wellness journal conflict resolution evidence

Date: 2026-12-22
Status: implemented; canonical gates passed, controlled CI pending

## Scope

This validation covers the technical prerequisites for resolving a Wellness
journal compare-write conflict without inventing the member-facing resolution
UX. It proves that the authoritative server row is preserved beside the
conflicted local row, that accepting that copy reconciles locally without a
network mutation, and that deliberately keeping the local copy rebases it as a
new operation. It is not a production migration, a server schema change, a
member-facing resolution design, or authorization to activate any cutoff.

## Reproduction

Validation 0176/0191 established the failure state: after two devices edited
one synced journal row offline, the first admission remained authoritative and
the second device kept its words pending with exact `sync_conflict`. However
the encrypted local row had no device-local copy of the authoritative server
row and the public core had no resolution primitive. Before this correction
the pre-fix tree contained no `journal_use_server_row`, no
`journal_keep_local_row`, no `server_copy_read` schema/source surface, no
migration 0076 and no probe resolution mode:

`/home/ubuntu/journal-shadow-prefix.log`
SHA-256: `d35dfb82d1d8b6238a4e92ea150f8c3b38c38f7d8c5c1583b96cb5dfeb22712d`

The earlier live conflict evidence is
`/home/ubuntu/conflict-live-postgrest.log`
SHA-256: `6cc92b7ffb13029e6336ef9db4a9a0ad254be7f277fe9a7d6f9476b77cbd7ca4`.

## Root cause

The conditional-write fix correctly stopped silent last-writer-wins, but the
journal pull used `ON CONFLICT DO NOTHING` for a held row and kept no separate
authoritative copy. A device therefore knew that its row was refused without
having the server facts needed for an explicit resolution. There was also no
core operation for the two mechanically distinct resolution outcomes:
accepting the server's admitted state or deliberately rebasing the local
mutation. Editing a conflicted row cleared the visible error even though its
base revision had not been repaired.

## Correction

Migration 0076 adds device-local journal shadow columns and a read marker.
The first integration attempt also exposed an implementation defect: the new
migration was indexed but `SCHEMA_VERSION` still said 75, so a reopened vault
correctly failed closed as `schema_newer_than_app`. The version is now 76 and
the static contract requires the paired migration/version change.
The first canonical-gates attempt on the transferred tree exposed a second
integration defect: the new probe match arm lacked the semicolon required by
the repository's strict `semicolon_if_nothing_returned` clippy gate. The
scratch probe had been compile-checked but not run through that exact strict
clippy target. The arm is corrected, `cargo fmt --all --check` passes
(`/home/ubuntu/fmt-0192-fix.log`, SHA-256 `e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855`), and the strict focused
probe clippy target passes (`/home/ubuntu/clippy-0192-fix.log`, SHA-256
`90203c9f3975e56120b85dbecb6e2896a84f636b25af4163c92ee02a041123da`).
The marker distinguishes “the post-conflict pull proved the server has no
row” from “the server state has not been read since the refusal”.

The pull now keeps the authoritative row beside a conflicted local journal
row. The shadow never appears as a second journal entry and is never written
back implicitly.

The public Wellness facade now exposes two primitives through both binding
surfaces:

- `journal_use_server_row` accepts the authoritative copy last read, or the
  server's deletion of it, without making a network mutation;
- `journal_keep_local_row` reapplies the visible local mutation over the
  authoritative revision last read, increments the local revision and mints a
  new operation id.

An edit made while the conflict is unresolved updates the visible local words
but no longer clears `sync_conflict`/`key_conflict` or pretends the base was
repaired. The compiled app still exposes no member-facing resolution action;
that exact UX remains a founder/product decision.

## Regression evidence

Focused core tests:

`/home/ubuntu/tests-0192-real.log`
SHA-256: `4906281af03429988ccb97650a2db47f09890f886a8caef66a094b8489806deb`

Both tests pass. One proves the shadow copy is captured and accepting it
restores the authoritative body with no pending state or error; the other
proves editing a conflicted row keeps the conflict visible until
`journal_keep_local_row` rebases it, mints a new operation id and syncs the
revised local words.

Static contract suite:

`/home/ubuntu/static-0192-real.log`
SHA-256: `c984a9392099d5382cbbf9c7dabc6c8ad2266e5cad42394270396593be9c8d9d`

Thirty-six tests passed, including the migration, shadow capture, public API,
both binding surfaces, generated clients, probe modes and live-harness
assertions.

Binding generation evidence:

- Flutter bridge: `/home/ubuntu/journal-shadow-gen-wellness.log`, SHA-256
  `81d7cea9da5f6c00d6ad2eca5348028d57338f1d67255df3875d3e567c0a006b`.
- UniFFI/Kotlin/Swift generation: `/home/ubuntu/journal-shadow-uniffi-build.log`,
  SHA-256 `d6e773994725dd5c0e7c9f28e7eaf7506a8c46236c4ff08edee996a5962dd75a`.
- Probe compile check: `/home/ubuntu/journal-shadow-probe-check.log` passed
  with rc 0.

## Live integration evidence

Disposable PostgreSQL/PostgREST live evidence:

`/home/ubuntu/journal-shadow-live-postgrest.log`
SHA-256: `212756a0cacaa0fa4f6a740655bae43aee1491f46cd9fa7339b33a2045e57226`

The live harness passed with rc 0. In addition to the existing journal,
record, guide, habit, tick, check-in/day-mode and journey evidence, its
journal conflict-resolution probe proves:

1. the post-conflict pull makes `journal_use_server_row` reconcile the row
   to the first admitted body without pending state or error;
2. a second clean conflict can be deliberately resolved with
   `journal_keep_local_row`;
3. the rebased local body is admitted and converges back to the other device;
4. PostgreSQL finishes with exactly one authoritative row and four successful
   mutation receipts for the create and three admitted edits.

## Mutation evidence

`/home/ubuntu/journal-shadow-mutations.log`
SHA-256: `e80362b414b3598c6649cd6052da1fb3771e032dad8e13f4c18c2537afa8dba6`

Four targeted mutations were detected and the source was restored byte-exact
after each probe:

1. not capturing the authoritative copy;
2. clearing conflict evidence merely because the member edited the visible
   local words;
3. failing to increment the local revision when keeping local words; and
4. reusing the existing operation identity instead of minting a new one.

The first revision-increment mutation initially passed because the regression
test did not observe that invariant. That was a test-observability gap, not a
product failure; the regression now asserts the exact rebased local revision.
The first operation-identity probe itself was initially invalid because it
substituted the row id rather than reusing the old operation id; it was
corrected to mutate the SQL assignment so the same operation identity really
is retained, and the regression detects it.

## Binding client evidence

Client evidence on the final tree:

- Kotlin/JVM: `/home/ubuntu/journal-shadow-kotlin-test.log` SHA-256
  `28bfeca891652b384cabbc77a5dec4cacae8226379994abc97a275a7420b7070`
  passed 33/33 core checks.
- Swift: `/home/ubuntu/journal-shadow-swift-test.log` SHA-256
  `f765a1d1d525f93f462646bca0e04d6a33b8fae24be56c4eb4e99ab895759c24`
  passed 33/33 core checks and 6/6 design-token checks.
- The UniFFI library was rebuilt after the schema-version correction:
  `/home/ubuntu/journal-shadow-uniffi-rebuild.log` SHA-256
  `9bf5b8efeeb475764b08617b3ed00da66f175d9a82ba8181c0383b0109e839cb`.

## Boundaries and remaining decisions

- No production deployment, production migration, merge or real member data
  access occurred.
- The server schema and admission RPC are unchanged; migration 0076 is only
  in the encrypted local vault schema.
- The shadow copy is resolution evidence inside the encrypted product vault,
  not a synchronized second row and not a user-visible duplicate.
- The exact member-facing conflict-resolution UX remains undecided. This
  validation deliberately adds no app action, wording or placement for it.
- `journal_entry_deleted` tombstone semantics are unchanged. This validation
  covers compare-write conflicts (`sync_conflict`/`key_conflict`), not a
  product decision about resurrecting finally deleted journal pages.
- Record, guide, habit, tick, check-in/day-mode and journey conflict shadows
  remain separate prerequisites.

## Final tree checks

Integrated transfer checks on the real repository passed before the
canonical run:

- focused core tests: `/home/ubuntu/tests-0192-real.log`, SHA-256
  `4906281af03429988ccb97650a2db47f09890f886a8caef66a094b8489806deb`;
- static contracts: `/home/ubuntu/static-0192-real.log`, SHA-256
  `c984a9392099d5382cbbf9c7dabc6c8ad2266e5cad42394270396593be9c8d9d`;
- documentation validation: `/home/ubuntu/docs-0192-real.log`, SHA-256
  `c0195bb478a4529d6b9b6bd7c647368859175957abef7a8876fc1792e7bef756`.

One full-gates attempt then hit an intermittent WebKit navigation timeout
before the fixture page or product code ran
(`/home/ubuntu/gates-0192-webkit-timeout.log`, SHA-256
`e22ec89d49e4a1597eaaa5e1d403fa260a3f99cf6fc5914895a9da34f30c393b`). This was
classified as browser-process/infrastructure evidence, not a product failure:
the unchanged focused recovery matrix immediately passed all 24 browser/product
pairs (`/home/ubuntu/browser-recovery-repro-0192.log`, SHA-256
`86342566aba5a9ed65e8cacbfdff27a5e8a46a977b38514f553c980ae7bb4eaa`). No
in-page behavioral assertion was retried, removed or weakened.

Canonical `tool/gates.sh` then passed on the final source tree with rc 0 and
`== all gates passed`:

`/home/ubuntu/gates-0192.log`
SHA-256: `3826a4a5c9c3d3314a6ad21cc1648fe6f0cc8a70f9876eadc22c3bc0de63ac02`

Controlled GitLab CI evidence is recorded on issue #3 after push.
