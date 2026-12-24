# Validation 0203: Wellness habit-row/tick conflict-resolution prerequisites

Date: 2026-12-23
Status: implemented; canonical full gates passed locally; controlled CI pending

## Scope

This validation covers the technical prerequisites for resolving Wellness
habit-row and per-day habit-tick compare-write conflicts. It proves that the
encrypted device vault keeps the authoritative copy read after a refusal, that
accepting the server copy reconciles without another network mutation, that
keeping local work deliberately rebases the exact local mutation as a new
operation, that authoritative habit archives cannot be reopened accidentally,
that a conflicted habit row missing from the bounded ordinary collection is
read by exact id, and that conflicted tick states outside the ordinary 14-day
pull can still be read by exact habit/day as resolution evidence.

This is not member-facing conflict-resolution UX, a production migration, a
production deployment, or authorization to merge, deploy, activate hosted AI
or change privacy policy.

## Reproduction

The pre-fix probe reproduced the defect directly: neither hidden authoritative
copies nor use-server/keep-local primitives existed for habit rows or ticks;
targeted conflict tick reads were absent; the Flutter bridge, UniFFI adapter
and live probe exposed no resolution surface; and the live harness had no
habit/tick resolution proof. Every pre-fix check was false:

`/home/ubuntu/habit-resolution-prefix.log`
SHA-256: `faad7728b18c35717ea069447c95f02c318d30f62ce11c49039619cd3041c51f`

Implementation validation exposed two additional fail-closed gaps and three
integration misses before closure. The first formatting miss was caught by
the canonical gate, corrected mechanically, and the strict focused evidence
was rerun on the corrected tree. The first fail-closed gap was: an absent
authoritative habit row has no exact server revision, so a keep-local rebase
must not invent one. The final implementation returns `InvalidCheckin` in
that case; accepting the authoritative absence is the only resolution. A
regression proves the boundary.

The second gap was more severe: hidden-copy absence was inferred from the
ordinary habit collection even though PostgREST can cap that collection. A
conflicted row omitted only because of paging could therefore be mistaken for
authoritative absence. The focused regression initially failed with copy
state `(1, None, None)` where `(1, Some("server small"), Some(2))` was
required:

- reproduction `/home/ubuntu/habit-targeted-prefix-test.log`, SHA-256 `975fab499b1f3682fd1a5532ed6d523711bccf04207ce0eb268f120f4b70e1a6`;
- corrected focused pass `/home/ubuntu/habit-targeted-fix-test.log`, SHA-256 `83406345908a15882ea1d34d7f74856c56e5394d795a4ecd7e3c1f905e90b3b6`.

## Root causes

1. Validation 0202 exposed independent habit-row and tick conflict state, but
   the vault discarded the authoritative row/state after the refusal pull. A
   thin client could say that a conflict existed yet had no exact evidence
   from which to resolve it.
2. Habit-row mutations and tick mutations shared the same architectural need
   but are independent synchronization groups. A single resolution operation
   or copy would incorrectly couple them.
3. Tick pulls are intentionally limited to the last 14 days. Without exact
   targeted reads, a conflicted tick older than that window could remain
   visible but lack the authoritative state needed for resolution.
4. The ordinary habit collection is bounded by PostgREST. Treating omission
   from that collection as authoritative absence could destroy the local
   projection when the row actually existed but fell outside the page.
5. Habit removal is archival, and the server forbids reopening an archived
   row. A generic keep-local rebase could otherwise attempt exactly that
   forbidden transition.

## Corrections

Store migration 81 adds encrypted device-local hidden-copy fields to habit
rows and tick rows. They are resolution evidence only: they are never rendered
as extra habits or answers and are never written back implicitly. New local
mutations clear stale copies; exact successful admissions clear them after the
matching revision is admitted.

After a compare-write refusal, the authoritative pull writes the hidden habit
or tick copy. `habit_use_server_row` replaces the local habit with the exact
server copy, restores a conflicted active row over a local archive, accepts
an authoritative archive, or removes the local projection when authoritative
absence was read. `habit_tick_use_server` applies the exact present or
intentionally absent tick state, or removes the local tick state when no
authoritative state exists. Both are device-local reconciliation and perform
no network mutation.

`habit_keep_local_row` and `habit_tick_keep_local` clear the conflict and
rebase the exact local mutation over the server-issued revision last read,
with a fresh operation id. If the server already has the same facts,
reconciliation is device-local and no network mutation is needed. Habit
keep-local fails closed when no exact server base exists and never keeps an
active local row over an authoritative server archive, because the server's
`portal_habits_no_reopen` verdict forbids reopening it.

Habit synchronization now reads each conflicted habit row by exact id when
the ordinary collection does not already contain it. Tick synchronization
reads exact conflicted habit/day states even outside the ordinary 14-day
window. These targeted reads are resolution evidence only: they do not widen
ordinary retention and do not claim that ordinary collection paging is
complete. The Wellness facade, Flutter bridge and UniFFI adapter expose the
same four primitives in the same commit, with generated code regenerated. The
live probe exposes them for disposable PostgreSQL/PostgREST integration
evidence. Wiki synchronization and core API documentation were updated with
the copy, rebasing, no-reopen, bounded-collection and targeted read rules.

## Regression evidence

Implementation patch before this validation record:

- `/home/ubuntu/habit-resolution-0203.patch`, SHA-256 `9d6d821a35173ec5ddaeee196d3d350190bd866c56f334ceb3e6eba01b8a4d25`.

Focused real-core regressions are included in the strict Rust evidence below:

- habit use-server accepts an authoritative edit with no network mutation;
- habit keep-local rebases an edit as exactly one new operation;
- a conflicted local removal can be kept as one new archive operation;
- accepting the authoritative active row restores it without a network mutation;
- accepting an authoritative archive keeps the habit out of the active list;
- keep-local cannot reopen a server-archived habit;
- keep-local fails closed when no exact server base was read;
- matching habit and tick facts reconcile without a network mutation;
- tick use-server and keep-local resolve independently;
- an out-of-window conflicted tick receives targeted resolution evidence;
- a conflicted habit omitted from the bounded ordinary collection receives exact targeted evidence.

Compilation and binding-surface evidence:

- `/home/ubuntu/habit-resolution-bridge-gen.log`, SHA-256 `ecb4a2ed1adc853378081cbabc760b7f85212fc74619c8244b77883074825501`: Wellness Flutter-bridge regeneration passed.
- `/home/ubuntu/habit-resolution-uniffi-gen.log`, SHA-256 `1197431de64596e93823deb3fd747ca95175c536e6272c2c287af7484728718a`: UniFFI Kotlin and Swift generation passed. The generator reported missing optional local formatters; generated whitespace-only formatting was normalized narrowly against the committed baseline without changing semantics.

Disposable PostgreSQL/PostgREST integration evidence:

- `/home/ubuntu/habit-resolution-live-postgrest.log`, SHA-256 `b9d0d215e9f22402c817697325c88ccee5ef3ec3925fed68d01afdefc671a82c`; exit `rc:0`. Exact proof lines:

```text
wellness core habit-row resolution probe: {"keep_local_habit_id": "11c87d62-2e33-41e0-8c1d-5d6201e1bf1e", "keep_local_new_operations": 1, "use_server_habit_id": "152dcad0-ad68-41e0-85ec-9f5bcfa30e88", "use_server_new_operations": 0}
wellness core habit-archive resolution probe: {"accepted_archive_habit_id": "75e996fa-9641-4917-bff7-5a44cc5eeee4", "accepted_archive_new_operations": 0, "kept_removal_habit_id": "357e8feb-41fb-4804-9710-3d89a64ba34e", "kept_removal_new_operations": 1, "restored_habit_id": "6efc269a-bbbe-412b-9b08-9f4b62bc42de", "restored_new_operations": 0}
wellness core habit-tick resolution probe: {"keep_local_day": "2026-12-23", "keep_local_habit_id": "084f7068-a091-410c-86e8-645a157dd868", "keep_local_new_operations": 1, "out_of_window_day": "2026-11-23", "out_of_window_habit_id": "b0140862-559d-4fdf-b831-7efb43b5b439", "out_of_window_new_operations": 0, "targeted_read_outside_window": true, "use_server_day": "2026-12-23", "use_server_habit_id": "8f2c8582-4a57-470b-af55-6b8f88bd57e6", "use_server_new_operations": 0}
wellness core habit targeted-resolution probe: {"habit_id": "3f5f5631-7612-4ede-b815-ed94f4d24deb", "ordinary_collection_omitted": true, "ordinary_collection_rows": 1000, "targeted_read_exact": true, "use_server_new_operations": 0}
```

These are real public-core states after multi-device writes through disposable
PostgreSQL/PostgREST. Receipt counts prove use-server reconciliation performs
no network mutation and keep-local reconciliation is exactly one deliberate
new operation. The archive line proves all three archive boundaries: accepting
an authoritative archive, keeping a local archive, and restoring the active
authoritative row. The tick line proves independent tick resolution and exact
targeted evidence outside the ordinary pull window. The final line proves
the same exact-resolution boundary when PostgREST's explicit 1,000-row
ordinary collection page omits the conflicted habit even though the row
exists.

Mutation evidence:

- `/home/ubuntu/habit-resolution-mutations.log`, SHA-256 `d8b74fb1586a234db4874d022c10fdce3c246bae2a7f521d0537c8b22d3be51d`; 6/6 detected: not reading habit copies, reopening a server-archived habit, inverting the tick use-server state, skipping targeted habit reads, skipping targeted tick reads, and needlessly remutating a matching tick. The restored control passed.

Static, migration and feature evidence:

- `/home/ubuntu/habit-resolution-static.log`, SHA-256 `297f960940fc08536955c0a59c26f44317489cee05916220926351ad43a89636`: 46/46 static contracts passed.
- `/home/ubuntu/habit-resolution-migration-contract.log`, SHA-256 `0d7c4f04b6b6ea526322bc96600d3ba62e40fb6cb817e3fb44b73a9ccb38f67b`: Wellness migration-contract and SQL-aware scanner checks passed.
- `/home/ubuntu/habit-resolution-product-features.log`, SHA-256 `056cb02b4860202b6e09cfc33a5b2de11b9447759beec69ff911d8fcfcbeb37c`: product feature composition checks passed.

Strict Rust and native binding evidence:

- `/home/ubuntu/habit-resolution-rust.log`, SHA-256 `4d7ed21f3d42c576c3f6caa71cd23d57d986e20b96aedfb0fe935af4ca5d2308`: formatting, strict core clippy, product bridge compilation, UniFFI compilation and all focused exact regressions passed.
- `/home/ubuntu/habit-resolution-kotlin.log`, SHA-256 `c8837252cd0be1abb2e836e45ea9def59d1b3f72437e751f9ab42942e9684982`: 33 Kotlin/JVM tests passed against the regenerated UniFFI surface with `--rerun-tasks`; the new methods are asserted on the real preview core.
- `/home/ubuntu/habit-resolution-swift.log`, SHA-256 `d100d76b7c2eb6048a52aae603f5014169c1d9e5c339969cc5245a9c7776c2b7`: 33 core Swift tests passed against the regenerated UniFFI surface, plus 6 token tests; the new methods are asserted on the real preview core.

Documentation validation before commit:

- `/home/ubuntu/habit-resolution-docs-final.log`, SHA-256 `50f0a3e81d3bf4a6283ef9dcfb6f28ba45d88577747f6de68d441172818e92e3`: clean across 368 Markdown files.

## Full gates

The first canonical aggregate-gates attempt exposed one integration miss the
focused evidence had masked: the new truncation regression used
`[habit.clone()]` where strict aggregate Clippy requires
`std::slice::from_ref(&habit)`. The focused evidence command itself had a
harness defect: without `set -e`, its final `rc` reflected only the last
focused test rather than the first failing strict step. The regression was
corrected mechanically, the evidence harness was changed to fail on its first
strict step, and strict evidence is being rerun before a fresh canonical
`tool/gates.sh`. The failed attempt is retained at
`/home/ubuntu/gates-0203-clippy-failure.log`, SHA-256
`08aa9fdd9df4ecb98ebae7ef430814eeae025a0ddeaf4d2a19a00bb07c41f081`; it must
not be cited as passing evidence.

The second canonical aggregate-gates attempt reached the compiled cross-product
browser matrix and exposed an independent harness observability defect in
`webkit/hr`: the forced save failure was visible, but the write-attempt probe
could read as empty because WebKit replaced the document while retrying and the
probe kept its evidence in a per-window array. Diagnostic evidence in
`/home/ubuntu/diagnose-webkit-hr.log` (SHA-256
`e7fcfbcdeb92f8a2a70f7421e7ceda586e03bd7bdb114707af0f336a2c068fea`) shows repeated same-tab document
replacement with `createWritable` calls for `hr.vault` before and after those
replacements. No product assertion was weakened or skipped. The probe now
keeps write attempts in tab-scoped session storage: it survives same-tab
replacement, while the reopened tab still starts empty so the no-redundant-
rewrite assertion remains exact. The corrected focused matrix passed all 24
browser/product pairs: `/home/ubuntu/browser-retry-matrix-focused.log`,
SHA-256 `e080f75e64915fd925d27b9d3c774b8aaa46a846a95680bc5ab63448e862e119`.
The failed canonical attempt is retained at
`/home/ubuntu/gates-0203-browser-failure.log`, SHA-256
`0100bdc20fce53227be19272cee5eac8d2f58d053f992342bee2f0ad43cfb4e9`; it must
not be cited as passing evidence.

The third canonical `tool/gates.sh` attempt passed end to end, including the
corrected 24/24 cross-product browser recovery matrix and the required Linux
native runtime drill: `/home/ubuntu/gates-0203.log`, SHA-256
`ac14efb15a87980d2bee8253886adb6814fc600f2f084eb33d671b8adf1a8a02`, final lines
`== all gates passed` and `rc:0`.

## Boundaries

This is encrypted device-vault, binding, real-core and disposable
PostgreSQL/PostgREST integration evidence. Targeted conflict evidence is now
independent of bounded ordinary collection omission, but complete paging of
ordinary Wellness collections remains separate synchronization work and is
not claimed here. It is not physical-device evidence,
production deployment evidence, a production migration, or member-facing
resolution UX. Exact Wellness habit/tick resolution presentation remains
undecided and must not be inferred from these primitives.

A conflicted habit removal/archive still falls outside the active-habit
projection because removal archives the local row and `habits(day)` returns
active rows only. The exact unresolved product decision is whether that
conflict should reintroduce the archived habit in Today/Your days, appear in a
separate synchronization-resolution place, or use another member-facing
presentation. Validation 0203 supplies the technical resolution primitives but
does not decide that presentation. No merge or deployment is authorized.
