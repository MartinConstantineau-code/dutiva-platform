# Validation 0196: Wellness guide-line conflict visibility evidence

Date: 2026-12-22
Status: implemented; canonical gates passed, controlled CI pending

## Scope

This validation covers truthful member-facing visibility of a Wellness
field-guide line compare-write conflict. It proves that the real public core
exposes the durable refusal state for a visible conflicted guide line, that
both binding surfaces carry it, and that the compiled thin client explains the
state in English and French in the guide's line-editing surface without
exposing the server's raw code. It is not a production migration, a server
schema change, a member-facing conflict-resolution design, or authorization to
merge, deploy or activate any cutoff.

## Reproduction

Before the correction, the pre-fix `HEAD` tree had no `sync_error` on the
public `GuideLine`, no guide `sync_error` in the real-core pull probe, no guide
synchronization line in the field guide, no guide-specific conflict copy, and
no exact public guide-visibility assertion in the live harness. The executable
pre-fix inspection against those exact `HEAD` blobs reproduced each absence:

`/home/ubuntu/guide-visibility-prefix.log`
SHA-256: `e6900c6757034f714edd48c7952080b16c1a0efce873074cd3221cfe02204bab`

The underlying failure was already reproducible in live form through validation
0178: a second device could hold a refused visible guide-line edit, but a
member looking at that same line in the field guide had no truthful conflict
explanation.

## Root cause

The encrypted local store already retained the durable refusal internally after
the conditional-write correction. The public guide-line projection, however,
projected only `pending_sync` from that synchronization state and dropped the
stored error column. Both binding mirrors therefore had nothing truthful to
carry, and the thin client had no exact state to render.

## Correction

`GuideLine` now carries `sync_error` through the core type, the encrypted-store
projection, the Flutter bridge, UniFFI, and the generated Dart/Kotlin/Swift
clients. Its documentation states that the code is transport evidence and must
never be shown raw.

The real-core probe now emits the exact guide `sync_error`. It also emits the
line's section so the guide output cannot be confused with the journal's
similar `id`/body/pending/error shape. The monolithic live harness stages a
visible guide line on two devices: gamma's edit is admitted first, delta's
stale edit is refused, and the public row read back on delta must keep delta's
words, remain pending, and carry exactly `sync_conflict`.

The shared synchronization-line widget now renders each guide line's state in
the field guide with guide-specific bilingual wording: Dutiva has a newer
version of the line and the version here was not erased. No resolution action
is shown or invented.

Mutation testing exposed one evidence-observability defect in the first draft:
the guide probe's row shape was textually indistinguishable from the journal
probe's nearby row shape, so replacing the first matching `sync_error` output
mutated the journal output while the guide static contract still passed. The
probe now includes the guide section and the static contract requires that
exact guide sequence; the final mutation run detects all three targeted
mutations. The static contract was also tightened to require the exact guide
regression assertion sequence rather than a bare assertion text that the record
regression could also satisfy.

## Regression evidence

Focused real-repository core regression:

`/home/ubuntu/guide-visibility-core-test.log`
SHA-256: `57b46fd6cf910f3cf27cfdb7d410dbf7ac2295ce4ec5fdb40faf987f217be4e7`

The refused-guide-edit test passes and now requires the exact public
`Some("sync_conflict")` state.

Static contract evidence:

`/home/ubuntu/guide-visibility-static.log`
SHA-256: `34ae5d763b3de11ec7ae2eb25926d283c2e9a5e1acfa679e5262863c77e530d8`

The focused static contract passes, requiring the core/store projection, exact
probe output, guide-specific slices of both binding surfaces and generated
clients, guide-specific UI wording and wiring, widget regressions and
live-harness assertions. All 39 static contracts also passed:

`/home/ubuntu/guide-visibility-static-all.log`
SHA-256: `22b550154db1fcc9060b4a3230ff22ab202ce212e4c6d81ddf25b246872ea6bf`

Widget/catalogue evidence:

- Focused English/French widget regressions passed:
  `/home/ubuntu/guide-visibility-widget.log`, SHA-256
  `95f27b7196d6150b7a74047ce63013ce1dc9a458cf24511542cd718d37d41fbe`.
- Wellness catalogue tests passed:
  `/home/ubuntu/guide-visibility-l10n-test.log`, SHA-256
  `e9f4a80e198635c08d9bfef4399eb4a650c4cfeec172c3e198745ff9bbb6aaa1`.
- Flutter analysis passed with no issues:
  `/home/ubuntu/guide-visibility-flutter-analyze.log`, SHA-256
  `fd2b6812b8b960049012cf37778c288da59a8a0a0aeb2b18e1180443e7697f9a`.
- French review generation/check passed at 6,034 strings:
  `/home/ubuntu/guide-visibility-fr-review.log`, SHA-256
  `e3ad72977a71ff3ff45c27ed3ad27a86fb91c8fa260848dfe8d7f7b0a3b3ca62`.

Mutation evidence:

`/home/ubuntu/guide-visibility-mutations.log`
SHA-256: `76a39c90edc93b19efa497e5b35a1732b57a3682bb6c6632c95a68117630d44a`

All three targeted mutations were detected and restored: dropping the store's
public `sync_error`, making conflict wording fall back to the generic refusal,
and omitting the exact guide state from the live probe.

Live disposable PostgreSQL/PostgREST evidence:

`/home/ubuntu/guide-visibility-live-postgrest.log`
SHA-256: `94c449498b35bfca15548d6b3d9b6b367f4f4b92c2a1b36d2438037d8be2e33f`

The monolithic real-core harness passed. Its guide-visibility output proves:
`sync_error` was exactly `sync_conflict`, the local visible edit remained
pending with delta's words, the server row remained gamma's first admitted
edit, and exact state was `1|2` (one live authoritative row, two admitted
receipts). The final harness output explicitly includes exact public record
and guide conflict visibility.

Binding evidence:

- Flutter bridge regeneration: `/home/ubuntu/guide-visibility-frb.log`,
  SHA-256 `455238f999656eabb3bb17677b16426f7c54591303fa54f907f2cdc7acad2253`.
- UniFFI regeneration: `/home/ubuntu/guide-visibility-uniffi-regenerate.log`,
  SHA-256 `2d1fba7701afd2902b75b9add15d4980ac0c92e1de3866022d2fca7453e70f10`.
- Kotlin/JVM: `/home/ubuntu/guide-visibility-kotlin-test.log`, SHA-256
  `809750baec049aeb53e3691fabfbd71f3b321af7ad97cf0c30157f63dde09e54`; 33
  tests passed, zero failed.
- Swift: `/home/ubuntu/guide-visibility-swift-test.log`, SHA-256
  `6820d11d4712ebbf6717550c6b42e168bd4165e2c692a1ec5d536f7767f90891`; 33 core
  tests and 6 design-token tests passed.

Strict clippy evidence:

`/home/ubuntu/guide-visibility-clippy.log`
SHA-256: `eb3c955910ca929f8c3a12ec41fae333b0f2f1ec8e2b3bd7743c708a44d896f2`

## Full gates

Canonical `tool/gates.sh` passed with rc 0 and `== all gates passed`:

`/home/ubuntu/gates-0196.log`
SHA-256: `bf6caad5c3c0ad92fa0b150db6d1806d680a5876b0b2bec9735b69876955bd36`

Documentation validation after adding this record:

`/home/ubuntu/docs-0196.log`
SHA-256: recorded on the linked issue after the final documentation check

## Boundaries

This is encrypted-vault, compiled thin-client widget and disposable
PostgreSQL/PostgREST integration evidence. It is not physical-device evidence,
not production deployment evidence, not a production migration, and not
member-facing conflict-resolution UX. The exact member-facing Wellness
conflict-resolution design remains undecided and must not be inferred from the
visibility state.

The correction covers the field guide's authoritative line-editing surface.
Contextual uses of guide lines (the hard-day card, day-mode notes and pause
suggestions) flatten those lines into guidance rather than presenting editable
rows; whether those contexts need a distinct synchronization-state presentation
is a separate member-facing design decision not invented here. No merge or
deployment is authorized.
