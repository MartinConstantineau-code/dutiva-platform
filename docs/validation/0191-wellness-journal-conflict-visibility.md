# Validation 0191: Wellness journal conflict visibility

Date: 2026-12-22
Status: implemented; canonical gates passed, controlled CI pending

## Scope

Validation 0176 made Wellness journal writes conditional and fail-closed: a
stale same-row write is refused as `sync_conflict`, the server's first admitted
version stays authoritative, and the device's conflicting words remain local
and pending. However the public `JournalEntry` type exposed only
`pending_sync`. The durable `error` column stayed inside the encrypted store,
so a thin client could not distinguish an ordinary pending write from a
server-confirmed conflict without reimplementing a core rule.

This validation exposes the refusal state for journal pages through the core's
public type, both binding surfaces, and Wellness's compiled Flutter client. It
does not invent the unresolved member-facing conflict-resolution choice.

## Reproduction and root cause

Validation 0176's live same-row evidence already reproduced the defect. In
`/home/ubuntu/wellness-core-conditional-0176.log` (SHA-256
`cd58a9354cc010e01e37c1d52f50b3d98f577a8f62a2eec75fccd3b829889b0a`), the real
public-core probe proved the conflicted local body was preserved and printed
this exact row evidence:

```text
wellness core same-row conflict probe: {"authoritative_body": "gamma offline edit", "conflicting_body_preserved": "delta offline edit", "entry_id": "b4b0a3bd-cf47-4e5a-9344-bb456e924bab"} state=1|2
```

There was no `sync_error` fact to print: the generated Flutter type had only
`id`, `body`, `sharedWithMira`, `createdAt` and `pendingSync`, and the UniFFI
record mirrored the same incomplete shape. The compiled app's day card showed
the page and its visibility/edit/delete controls but no conflict state at all.

The root cause was an adapter/read-model omission, not missing server truth.
`journal_entries.error` already contained the durable refusal and the local
SQL queries already used it to compute `pending_sync`; the two SELECT statements
simply did not return it, `dutiva-types` did not carry it, and both binding
mirrors therefore could not expose it.

## Implementation

`JournalEntry` now carries `sync_error: Option<String>` in
`core/dutiva-types`. Both journal read paths in `core/dutiva-core/src/days.rs`
select the existing local `error` column: the direct journal list and the
"Your days" grouping. No synchronization, admission, overwrite or resolution
rule moved into the client.

The Flutter bridge mirror and generated Wellness bridge were regenerated in
the same commit; Dart exposes nullable `syncError`. The UniFFI remote record
was changed in the same commit and its Kotlin and Swift bindings were
regenerated. This preserves the binding-parity rule for a public core type
change.

The real public-core PostgREST probe now includes `sync_error` in its journal
pull JSON. The disposable same-row drill requires the conflicted device row
to keep the local body, remain pending and expose exactly `sync_conflict`.

Wellness's journal card now renders sync state in member-facing bilingual
copy:

- ordinary pending: "Waiting to sync";
- `sync_conflict`: Dutiva has a newer version of the page and the version on
  this device was not erased;
- any other refusal: Dutiva did not accept the version and the version on
  this device was not erased.

The raw server code is never displayed. There is deliberately no **use the
server version** or **keep this device** action: the exact member-facing
resolution choice remains a founder/product decision recorded as unresolved
in validation 0176. This validation implements only truthful visibility, an
independent technical prerequisite.

`docs/wiki/Sync.md` documents the public exposure and the deliberate absence
of resolution actions. The French review inventory is regenerated in the same
commit. `tool/ci_static_contracts_test.py` requires the core fields, both
binding surfaces, generated Kotlin/Swift evidence, live harness assertions,
bilingual widget coverage and no-raw-code behavior.

The first integrated canonical-gates attempt exposed one validation-patch
integration defect: `packages/dutiva_l10n/test/wellness_test.dart` still
required the Today catalogue to have exactly 98 entries even though the three
intentional bilingual sync-state messages made 101 correct. The focused widget
and static evidence had not covered that catalogue-count contract. The count
and explanatory comment are now corrected rather than bypassed; the focused
Wellness catalogue suite passes 11/11
(`/home/ubuntu/l10n-0191-fix.log`, SHA-256 `58046207efc21e41e189989b2b36c8eb86512e972f862285ef8dff9c5188ca8d`).

## Focused regression evidence

The focused Rust test
`api::tests::a_stale_journal_edit_is_refused_without_losing_the_local_words`
passes (`/home/ubuntu/conflict-core-test.log`, SHA-256 `42f97a815a66734176b236168a031146a4866c0db7e9a8bbfa0a92b6824facd3`). It proves
both public read paths: direct `journal_entries()` and the grouped
`your_days()` entries expose `sync_conflict` while the conflicting local words
remain pending and unrebased.

The targeted Flutter widget drills pass 4/4
(`/home/ubuntu/conflict-widget-tests.log`, SHA-256 `d3ca51a869bb715f6ddf01040acefc74b443ec6e08a525b71e495b9af681d798`):

- English conflict copy appears and raw `sync_conflict` does not;
- French conflict copy appears and raw `sync_conflict` does not;
- a non-conflict refusal uses distinct non-destructive copy and raw
  `key_conflict` does not;
- an ordinary unadmitted page says it is waiting to sync without conflict
  copy.

The static contract suite passes (`/home/ubuntu/conflict-static.log`, SHA-256
`b913fa15ceabd9d4eefaff325f208aa95cf0a662c9f12cd8a4b69d0c3f884500`). `dart run tool/check_docs.dart` passes
(`/home/ubuntu/conflict-docs-check.log`, SHA-256 `5e4948e53c46037b4c28e645c771970dc100d54c8af3f7fe765a844763d0889f`), and the French
inventory check passes (`/home/ubuntu/conflict-fr-check.log`, SHA-256
`a81c816e5e3e5d5dc182679540dbf3c6f34873370737dff4d0c461811a465fb6`). Flutter bridge generation completed
(`/home/ubuntu/conflict-gen-wellness.log`, SHA-256 `82b55944155418dbcdce73bb7420818c196e1c0cff8f19af22292885553f7df5`), as did
UniFFI Kotlin/Swift generation (`/home/ubuntu/conflict-uniffi-build.log`,
SHA-256 `c25e0d44c4a09d192b74f3904186cbac28f542a63cc38557ca7ec404d5aed7db`).

## Live evidence

`python3 backends/wellness/supabase/tests/member_row_sync_postgrest.py` passes
against disposable loopback-only `postgres:18` and `postgrest/postgrest:v14.1`
(`/home/ubuntu/conflict-live-postgrest.log`, SHA-256 `6cc92b7ffb13029e6336ef9db4a9a0ad254be7f277fe9a7d6f9476b77cbd7ca4`). In addition
to the pre-existing exact-retry, tombstone, convergence and conditional-write
evidence, the same-row journal probe now prints `conflict_error_exposed` as
`sync_conflict` and the harness fails if the conflicted device row does not
expose that exact state.

## Binding evidence

The generated Dart record contains nullable `syncError`; the generated Kotlin
`JournalEntry` contains `syncError: kotlin.String?`; the generated Swift
`JournalEntry` contains `syncError: String?`. The Kotlin JVM suite passes
(`/home/ubuntu/conflict-kotlin-test.log`, SHA-256
`6f8c6131eff9301b4ac82cbbec35cc1c1ab632c6269eb4debe22eea00060a2d7`). The
Swift 6.4.4 Linux check suite also passes: 33/33 core checks and 6/6 design
token checks (`/home/ubuntu/conflict-swift-test.log`, SHA-256
`d6c05482f2d9f6517ffeb3b84a7789e8c7cf97c3d1675abc72417a73bda866ac`). The
toolchain was the official Ubuntu 22.04 release archive, GPG-verified with the
Swift 6.x release signing key before use.

## Mutation evidence

Mutation rehearsals restore every file byte-identically and fail as required
(`/home/ubuntu/conflict-mutations.log`, SHA-256 `cd0b84b011da31349e87c62e059c28de0944afc5f1aa6bc8beab0600c5ea2716`):

- hiding `error` from the direct journal SELECT makes the focused Rust test
  fail;
- hiding `error` from the grouped "Your days" SELECT makes the focused Rust
  test fail;
- rendering pending copy for `sync_conflict` makes the widget drill fail;
- rendering the raw server code makes the widget drill fail;
- removing the live harness's exact `sync_error` assertion makes the static
  contract suite fail.

## Architectural assessment

The visibility rule remains in the core: SQL selects durable local refusal
state once, the public type carries it, and adapters are data-only. The UI
only maps already-exposed state to bilingual copy. No client recomputes a
conflict from revisions, writes a verdict, or chooses a resolution silently.

This is not the final conflict-resolution experience. It does not let the
member adopt the server's version, retry the device version over the newer
base, compare versions, or resolve a deletion conflict. Those actions require
the exact product decision that remains outside this validation. The floor
implemented here is nevertheless materially safer than the prior state: the
member is no longer shown a conflicted journal page as if nothing special had
happened.

## Boundaries

- Live evidence is disposable loopback PostgreSQL/PostgREST evidence, not
  hosted Supabase, production, production migration or member-data evidence.
- This validation covers journal pages only. Records, field-guide lines,
  habits, habit ticks, check-ins, day modes and journey switches still need
  equivalent public visibility/resolution prerequisites where their public
  types hide refusal state.
- deletion conflicts remain outside the visible journal-card path because
  deleted rows are not rendered as ordinary live pages; resolution of that
  state is part of the undecided member-facing resolution design.
- No production deployment, migration, merge, hosted-AI activation or real
  member data access is performed or implied.

## Canonical evidence

Canonical `tool/gates.sh` passed on the exact committed tree
(`/home/ubuntu/gates-0191.log`, SHA-256 `8c73de69fa860857c881e77f4079531ccac02fd7d00c0fcc2e414bb328a43c36`). Controlled GitLab CI evidence is recorded on issue #3 after push.
