# Validation 0200: Wellness check-in/day-mode conflict visibility evidence

Date: 2026-12-23
Status: implemented; canonical gates passed

## Scope

This validation covers conflict visibility for Wellness check-in content and
its independent day-mode column group. It proves that the real public core
exposes the durable day-mode transport state separately from content state,
that live same-row conflicts preserve that distinction, and that the member-
facing collapsed and opened check-in surfaces state conflicts in English and
French without erasing the local version.

This is not member-facing conflict-resolution UX, a production migration, a
server schema change, or authorization to merge, deploy, activate hosted AI or
change privacy policy.

## Reproduction

The pre-fix tree stored `mode_error` in the encrypted vault but did not expose
it in `CheckinView` or either binding surface. The opened check-in card used
only generic save-failure wording for a content refusal, had no day-mode
conflict line, and the collapsed completed-check-in row had no conflict state
at all:

`/home/ubuntu/checkin-visibility-prefix.log`
SHA-256: `a8167a135da739348542b60e484c0163073ed9bd4bf7acf574b58599f278e9bf`

## Root cause

Content and day mode synchronize as independent column groups over one legacy
physical row. Validation 0181 made those writes conditional, but the public
`CheckinView` carried only the content error as `refused`; `mode_error`
remained internal synchronization state. The thin client therefore could not
tell a day-mode conflict from a content conflict, and the collapsed completed
check-in hid even the content conflict until the member reopened the card.

## Correction

`CheckinView` now carries `mode_refused` beside the existing content `refused`
as transport state, never member-facing copy, through the Flutter bridge and
UniFFI bindings. The probe and live harness expose the distinction.

The collapsed completed-check-in row and the opened card both use the shared
synchronization-state line. Content and day mode have separate bilingual
conflict/refusal copy; neither surface presents a resolution action because
that product decision remains undecided. Unsaved edits no longer hide an
already-held server conflict.

The test double now preserves the independent column groups the same way:
saving content keeps the day-mode refusal state, and saving a mode keeps the
content refusal state while retrying the mode.

Generated Flutter, Kotlin and Swift bindings are regenerated in the same
commit, preserving the binding-parity rule.

## Regression evidence

Pre-fix reproduction:

- Prefix probe `/home/ubuntu/checkin-visibility-prefix.log`, SHA-256 `a8167a135da739348542b60e484c0163073ed9bd4bf7acf574b58599f278e9bf`: `mode_refused` absent, exact content/day-mode conflict lines absent, catalogue copy absent.

Implementation patch before this validation record:

- `/home/ubuntu/checkin-visibility-0200.patch`, SHA-256 `45370bdd7cdf1fa1db72622caf84d03d8e71a848e1789a25c4e6f2238fe1a1f2`.

Focused Rust regression evidence after mutation restoration:

- `/home/ubuntu/checkin-visibility-core-final.log`, SHA-256 `9be64263e69975c553acc315189561cbbc13bfd72a3970caca20092dfd7ae1cc`: `a_stale_checkin_content_edit_is_refused_without_overwriting_the_server` passed 1/1 and `a_stale_day_mode_edit_is_refused_without_false_success` passed 1/1. An earlier evidence command used the wrong content-test filter and showed zero selected tests; it was not counted, and the exact corrected evidence above is the evidence of record.

Bilingual widget evidence after mutation restoration:

- `/home/ubuntu/checkin-visibility-widget-final.log`, SHA-256 `41d047f75cf3b8fd3e36984ee0ec35d8f2433bd245faa1f13dfc052fb4c3d7d4`: the English content-conflict regression passed 1/1 and the French day-mode-conflict regression passed 1/1. Both prove the state is visible in the collapsed completed-check-in row, remains visible after opening the card, and preserves the local note or choice.

Disposable PostgreSQL/PostgREST integration evidence:

- `/home/ubuntu/checkin-visibility-live-postgrest.log`, SHA-256 `8344447f3f73d1f5e6522a52c3a95f16e6a4ca2a713360fc445e30954b71ad42`; exit `rc:0`. Exact proof lines:

```text
wellness core same-row check-in conflict probe: {"authoritative_mood": 4, "day": "2026-11-16", "stale_edit_rejected": true, "stale_refused_visible": true} state=4|2
wellness core same-row day-mode conflict probe: {"authoritative_mode": "steady", "day": "2026-11-17", "stale_mode_refused_visible": true, "stale_mode_rejected": true} state=steady|2
```

The harness separately asserts that the independent day-mode conflict does not appear as a content refusal. Validation exposed that the first corrected harness asserted this state without printing the visibility booleans or naming check-in/day-mode visibility in the final proof. That observability defect was corrected and the live drill rerun; only the rerun above is counted.

Mutation evidence:

- `/home/ubuntu/checkin-visibility-mutations.log`, SHA-256 `06f5ed283c18d116a6a832a22c812ed2d54e254b7c1f94fe545e23517e589373`; 5/5 detected: hiding `mode_refused` in the core, reading the content error as the mode error, hiding the collapsed conflict, hiding the opened-card conflict, and weakening the French day-mode copy all failed their regression tests.

Static and runtime binding evidence:

- `/home/ubuntu/checkin-visibility-static-all.log`, SHA-256 `f6d7b010566bc4682583b4bff686c7e269ec1e0f53faa7956e86572e9c220a16`: 43/43 static contracts passed.
- `/home/ubuntu/checkin-visibility-kotlin.log`, SHA-256 `a901ffc95cb0c7ebfafef293bab15bc34ea2a65b817dd51bea2cf9b9f769a14e`: 33 Kotlin/JVM tests passed against the regenerated UniFFI surface.
- `/home/ubuntu/checkin-visibility-swift.log`, SHA-256 `9449dcb889ee73ed48fb99a042f5e15c75355e0f24c1a82a1bda0f1136746681`: 33 core Swift tests passed, plus 6 token tests.
- `/home/ubuntu/checkin-visibility-rust.log`, SHA-256 `b31758bbdb008e624ed31620f0ebd515f9de9a11bfa5ce2c21cc3150d74e2772`: strict formatting and clippy passed.
- `/home/ubuntu/checkin-visibility-flutter-analyze.log`, SHA-256 `2230436838d72a7c4294eec968fb0eb354fe9c5a116351454be359211d935939`: no Flutter analysis issues.
- `/home/ubuntu/checkin-visibility-dart-format.log`, SHA-256 `7e81190e7ff7eb6b32581092f0184c68d6a04dead7e5a21ed78745138513866b`: six edited Dart files formatted with zero changes required.
- `/home/ubuntu/checkin-visibility-l10n.log`, SHA-256 `58046207efc21e41e189989b2b36c8eb86512e972f862285ef8dff9c5188ca8d`: the Wellness catalogue suite passed 11/11.
- `/home/ubuntu/checkin-visibility-fr-review.log`, SHA-256 `1c3eb04883c76b79a8ecbcb9d7677056d0a4f42bfb895e3c9d938564ca7dbfcd`: French review metadata is up to date with 6041 strings.

Validation also exposed and corrected two integration/evidence defects before commit: the Wellness catalogue count initially remained at 101 rather than the correct 105, and the French review metadata initially omitted the four new bilingual strings. Both corrections are included in the evidence above.

## Full gates

Canonical `tool/gates.sh` passed end to end, including strict Rust checks,
product feature composition, dependency security, WASM/native/binding checks,
Flutter application and package suites, browser matrices, documentation checks
and the required Linux native runtime drill:

- `/home/ubuntu/gates-0200.log`, SHA-256 `d339c6a652ca0b92f1e144351b003f1973e95f38e9f1ad8114397105ef54f1d4`; ended `linux native runtime: passed`, `== all gates passed`, `rc:0`.

The gate run changed only the executable bit of
`packages/dutiva_bridge/cargokit/run_build_tool.sh`; that mode noise was
restored and is not part of the correction.

Final documentation validation is clean across 365 Markdown files:
`/home/ubuntu/docs-0200.log`
SHA-256: `915e0258b52148a8e4be1034003667410de6a5e9ded602bd65c4c08be41d8049`

## Boundaries

This is device-local encrypted-vault, widget and disposable
PostgreSQL/PostgREST integration evidence. It is not physical-device evidence,
production deployment evidence, a production migration, or member-facing
resolution UX. The exact Wellness conflict-resolution design remains undecided
and must not be inferred from this visibility. No merge or deployment is
authorized.
