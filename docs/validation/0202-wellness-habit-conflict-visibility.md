# Validation 0202: Wellness habit-row/tick conflict visibility

Date: 2026-12-23
Status: implemented; canonical gates passed

## Scope

This validation covers the visibility prerequisites for Wellness habit-row and
per-day habit-tick synchronization conflicts. It proves that the two
independent synchronization groups are exposed independently by the real core,
that the member sees bilingual conflict wording rather than a transport code,
and that a conflicted completed tick does not disappear merely because every
habit answer for the day is otherwise complete.

This is not member-facing conflict-resolution UX, a production migration, a
production deployment, or authorization to merge, deploy, activate hosted AI
or change privacy policy.

## Reproduction

The pre-fix probe reproduced the defect directly: habit-row and tick-row
transport state existed in storage, but the public core and bindings exposed
only one folded boolean, no independent refusal codes, no bilingual member
explanation, and no end-to-end live visibility proof. Every pre-fix check was
false:

`/home/ubuntu/habit-visibility-prefix.log`
SHA-256: `dff2816510e10cdb4d9d0683854f3daf23eb03e882e1b5ccb0ea2ddb1fda1d1e`

Implementation validation then exposed a second real visibility defect: when
the conflicted tick was also the day's only completed habit answer, the Habits
private moment left the feed because all answers were marked done. The conflict
was therefore hidden exactly when the completed state most needed to remain
visible.

The first UI implementation also placed the explanation inside the habit toggle
target. The widget regression caught that tapping the explanation could toggle
the local answer; the explanation was moved outside the toggle before commit.

## Root causes

1. Habit rows and tick rows already had independent pending/refusal state in
   the local store, but `habits(day)` folded them into one `pending_sync`
   union and discarded the independent error values. Thin clients could not
   know which group was refused without violating the thin-client rule.
2. The private-moment rule treated “all habits done” as sufficient to hide
   the Habits moment. It did not distinguish cleanly synchronized completion
   from completion whose tick or habit row was still device-held or refused.
3. The Wellness client had no habit-specific bilingual conflict/refusal copy
   or rendering path even if a client-side adapter attempted to infer the
   state. Raw `sync_conflict` is transport state, never member-facing copy.

## Corrections

`Habit` now exposes independent habit-row and tick-row pending flags and
optional synchronization error values beside the compatibility union. The
union remains only as aggregate transport state; members are shown the
independent explanation for the affected group.

The Habits private moment now remains visible when any visible habit has
pending or refused habit/tick synchronization state, even when every answer
for the day is otherwise complete. A cleanly synchronized completed habit
still leaves the feed for the day.

The Wellness habit card renders independent bilingual state lines below the
habit control, outside the toggle target. Conflict wording says Dutiva has a
newer version and that the local version or answer was not erased; refusal
wording says the version or answer was not accepted and was not erased. The
raw transport code is never rendered.

The Flutter bridge and UniFFI adapter expose the same independent fields in
the same commit, with generated code regenerated. Kotlin and Swift checks now
assert the fields on the real preview core. The live probe exposes the fields
so the disposable PostgreSQL/PostgREST harness verifies real-core behavior
rather than client inference.

Wiki synchronization, core API and Wellness client documentation were updated
with the independent-group rule and the completed-conflict moment-retention
rule.

## Regression evidence

Implementation patch before this validation record:

- `/home/ubuntu/habit-visibility-0202.patch`, SHA-256 `c6c6b213de29eff39f86c2b425145fb86d162fc2046c062f40f698e5b016a5e5`.

Focused real-core regressions:

- `/home/ubuntu/habit-visibility-core-focused.log`, SHA-256 `280eca3ab3b6e47cf37c6cbc8392c306955ffb2ff72f029944c1f4f649b96b4e`: `a_refused_habit_edit_remains_visibly_pending` and `a_stale_tick_retick_is_refused_without_overwriting_the_untick` each passed 1/1. The tests assert independent row/tick state, preservation of the local version or answer, exact reconciliation clearing, the cleanly synchronized hidden-moment negative case, and the conflicted completed-tick visible-moment positive case.

Compilation and binding-surface evidence:

- `/home/ubuntu/habit-visibility-core-check.log`, SHA-256 `a8aa6337b17b4c0310b4726fba15640d300b7490dab3053787e9a2398f25a165`: `cargo check -p dutiva-core --features wellness` passed.
- `/home/ubuntu/habit-visibility-gen-bridge.log`, SHA-256 `3145866feb808fb86430775622cf0dd2775d1b4bab6fd95cfcb28ca1f2001879`: Wellness Flutter-bridge regeneration passed.
- `/home/ubuntu/habit-visibility-bridge-check.log`, SHA-256 `c291e786eba571df2a96602a9e8cb2ef1ac9df67549233911d28b403de703d89`: the product bridge compiled.
- `/home/ubuntu/habit-visibility-uniffi-gen.log`, SHA-256 `1ea28bb9591c4474681b1c70b158c41213cd8c6627b8833a62f8ed62db1e1eb4`: UniFFI Kotlin and Swift generation passed. The generator reported missing optional local formatters; generated whitespace-only formatting was normalized against the committed baseline without changing semantics.

Widget and client evidence:

- `/home/ubuntu/habit-visibility-widget.log`, SHA-256 `6b3a3ca26b0a56a558ecbcaf8c3c4e396e88aa3a5ede951ef4e4ab71c855ecec`: the English habit-row conflict and French tick-conflict widget regressions passed. They assert the exact bilingual copy, no raw `sync_conflict`, preservation of the local version/answer, and that tapping the state line does not toggle the habit.
- `/home/ubuntu/habit-visibility-flutter-analyze.log`, SHA-256 `2e3988f75379b0cc7eed3513ab9b73f63aab64806b9c8120d686f9aa36361e25`: no Flutter analysis issues.
- `/home/ubuntu/habit-visibility-l10n.log`, SHA-256 `c987142d7b4b5e624e3eed7993f771d9cf92d6aa740213206540f0ed72d71ded`: the focused localization catalogue tests passed with the corrected count.
- `/home/ubuntu/habit-visibility-fr-review.log`, SHA-256 `7eae96b4626c3dd0d6f71935f563afc10ad9aa28b1c0e85491762788b57afb57`: French review metadata regenerated and `--check` passed for 6045 strings.

Disposable PostgreSQL/PostgREST integration evidence:

- `/home/ubuntu/habit-visibility-live-postgrest.log`, SHA-256 `771163672e958635368d6be75948d7c5754493d50fd08f7ddbd626472d7f42bd`; exit `rc:0`. Exact proof lines:

```text
wellness core habit conflict-visibility probe: {"habit_id": "36b11739-2eb5-4265-915d-68861689fb87", "habit_pending_sync": true, "habit_sync_error": "sync_conflict", "independent_tick_clean": true, "local_small_version": "delta visible small", "tick_pending_sync": false, "tick_sync_error": null}
wellness core habit-tick conflict-visibility probe: {"day": "2026-12-23", "habit_id": "69b4d636-0630-47c1-8835-14c7e4f78279", "habit_pending_sync": false, "habit_sync_error": null, "independent_habit_clean": true, "local_done": true, "tick_pending_sync": true, "tick_sync_error": "sync_conflict"}
```

These are public-core states read after real multi-device writes through
disposable PostgreSQL/PostgREST. The first line proves a refused habit-row edit
remains local and visible while the independent tick group is clean; the second
proves the inverse for a refused tick while the independent habit row is clean.

Mutation evidence:

- `/home/ubuntu/habit-visibility-mutations.log`, SHA-256 `6b0de246f7bfce8b503f4b4cc3cefba6af286f7a75c04896f4d03573097a0c7d`; 5/5 detected: hiding habit-row state, hiding the tick error, hiding the completed-conflict moment, miswiring the habit conflict copy, and not rendering the tick error. The restored control passed.

Static, migration and feature evidence:

- `/home/ubuntu/habit-visibility-static.log`, SHA-256 `ba713a1da316042658f8dec62852fc0240cffc00589a54b74eafef973497da76`: 45/45 static contracts passed.
- `/home/ubuntu/habit-visibility-migration-contract.log`, SHA-256 `48ca0ef2584e9d3d61841e3b3cae341db9f74db8675e4b76fe857f01a6222d10`: Wellness migration-contract and SQL-aware scanner checks passed.
- `/home/ubuntu/habit-visibility-product-features.log`, SHA-256 `ca2ccf24fa723528b1bdeb41416f839d543921edfad607beeb9fc5df257e89af`: product feature composition checks passed.

Strict Rust and native binding evidence:

- `/home/ubuntu/habit-visibility-rust.log`, SHA-256 `c6cf0e582d529ea17f08b7c5d49c3f8809c75e72ae3bbce3675c77ce8ac8b960`: formatting, strict clippy, product bridge compilation, UniFFI compilation and focused exact core tests passed. The `Habit` type carries a targeted `struct_excessive_bools` allowance because its independent synchronization groups must remain visible together rather than being collapsed or hidden behind client inference.
- `/home/ubuntu/habit-visibility-kotlin.log`, SHA-256 `1a4e42851ad33cf08fe33babeb4b4a697d548f3370f8af7eb92fb7962d2f87c0`: 33 Kotlin/JVM tests passed against the regenerated UniFFI surface with `--rerun-tasks`.
- `/home/ubuntu/habit-visibility-swift.log`, SHA-256 `07a103fe99ec2735bce49f046b418e5c063359cf761c3909e929a7b320a60279`: 33 core Swift tests passed against the regenerated UniFFI surface, plus 6 token tests.

Final documentation validation:

- `/home/ubuntu/habit-visibility-docs-final.log`, SHA-256 `ce547495755d9510d7a1b84a1c88f929f4d8cded7b9ca5353bc052ebe421fc54`: clean across 367 Markdown files including this validation record.

## Full gates

Canonical `tool/gates.sh` passed end to end, including strict Rust checks,
product feature composition, dependency security, WASM/native/binding checks,
Flutter application and package suites, browser matrices, documentation checks
and the required Linux native runtime drill:

- `/home/ubuntu/gates-0202.log`, SHA-256 `f8959c15ad0864eeba30558b6daded62b55a51184a880b37c464837da83823b0`; ended `linux native runtime: passed`, `== all gates passed`, `rc:0`.

The gate run changed only the executable bit of
`packages/dutiva_bridge/cargokit/run_build_tool.sh`; that mode noise was
restored and is not part of the correction.

## Boundaries

This is device-local encrypted-vault, binding, widget and disposable
PostgreSQL/PostgREST integration evidence. It is not physical-device evidence,
production deployment evidence, a production migration, or member-facing
resolution UX. Exact Wellness habit/tick conflict-resolution design remains
undecided and must not be inferred from these visibility primitives.

Habit-row and tick-row conflict-resolution primitives are still absent:
visibility does not yet retain authoritative server copies or offer
use-server/keep-local methods. Tick pulls remain windowed, so conflicts older
than the ordinary tick pull window need targeted resolution-state reads in a
later validation. A conflicted habit removal/archive falls outside the
active-habit projection because removal archives the local row and `habits(day)`
returns active rows only. The exact unresolved product decision is whether that
conflict should reintroduce the archived habit in Today/Your days, appear in a
separate synchronization-resolution place, or use another member-facing
presentation. No merge or deployment is authorized.
