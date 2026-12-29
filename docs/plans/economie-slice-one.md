# Économie slice one: local exact-money ledger foundation

**Status:** implemented_in_part; superseded as the forward-looking product-scope plan by [Économie restoration programme](economie-restoration-plan.md), 2026-12-29
**Next review:** before production migration/cutover, provider selection or public product claim
**Decision records:** [ADR-0043](../adr/0043-platform-public-surface.md), [ADR-0044](../adr/0044-experience-accessibility.md), [ADR-0045](../adr/0045-local-first-storage-backend.md), [ADR-0046](../adr/0046-identity-privacy-security.md), [ADR-0047](../adr/0047-ai-speech-autonomy.md), [ADR-0056](../adr/0056-product-consolidation.md)
**Audit input:** [transitional-app audit](../drafts/transitional-apps-audit.md), [implementation inventory](economie-slice-one-inventory.md) and [Imported personal apps](../wiki/Imported-personal-apps.md)
**Review path:** read sections 1, 3, 6, 8 and 13 first; treat the inventory as the detailed evidence appendix
**Implementation status:** Batch 1 core-domain foundation and Batch 2 local facade, backup/restore, exact CSV export, paging/archive contract and Flutter Rust Bridge surface are implemented; no UI, UniFFI surface, KindBudget importer, browser-persistence evidence, sync or assistant surface exists yet

This plan defined the first implementation migration slice for Dutiva Économie. Batch 1/2 implemented its exact ledger, facade, backup/export and bridge foundation. Its remaining forward-looking scope is superseded by the broader founder-approved restoration programme; this document remains important as the detailed record of the still-valid ledger, backup and migration constraints that do not conflict with that programme.

## How to read this plan

This first step is a private budgeting ledger on the device, not a complete KindBudget replacement. Start with [scope](#3-slice-one-scope), [execution batches](#8-execution-batches) and [success criteria](#15-success-criteria). For the built foundation, see [the core reference](../wiki/Core-Economie.md).

## More technical details

## 1. Recommendation

Build **Économie slice one** as a new core-native product slice:

- a new `economie` umbrella feature in `core/dutiva-core`;
- a product-owned `EconomieCore` facade;
- a product-only Flutter binding surface;
- a new thin Flutter app under `apps/economie/`;
- encrypted local structured storage with no account requirement;
- exact-money cash accounts, budget categories, transactions and recurring rules;
- encrypted export/backup and restore before any interactive sync exists;
- a copy-only KindBudget backup import path for the supported subset;
- bilingual, calm, adaptive interface behavior from the first screen.

Do **not** copy KindBudget's Kotlin app forward mechanically. Port its proven invariants, canonical payloads, edge cases and test expectations into the Rust core, then let the Flutter client remain thin.

Do **not** implement cross-device sync, Firebase, Google sign-in, AI coach, Smart Drop, bank/provider integration or a super-app boundary in this slice.

## 2. Why this is the first slice

The audit's ordering stands:

1. KindBudget has the strongest exact-money/local-first invariants of the transitional apps.
2. Its durable financial rules are narrower and less risky than Intelligence's assistant authority, memory and server problems.
3. Économie can prove the migration pattern without needing a backend, hosted AI or cross-device protocol on day one.
4. AI remains central across the ecosystem, but ADR-0047 makes assistant authority a high-risk shared platform concern; it should not be the first migration problem merely because AI is strategically important.

This slice is not the public launch of Économie. It is the foundation slice on which later budgeting, assistant and synchronization slices build.

Fit assessment:

- **Maintainability:** high relative to the alternatives because durable rules move into one Rust core and the transitional Kotlin remains reference material.
- **Privacy/security:** strong default posture because the slice is accountless, encrypted-local and network-free; backup cryptography still requires implementation evidence.
- **Portability:** strong because the core remains platform-neutral and the same Flutter client can target native, desktop and browser form factors without a product rewrite.
- **Scalability/performance:** appropriate for a personal ledger because local exact operations are bounded and no server coordination cost exists; large-history paging/export behavior must still be measured.
- **Infrastructure cost:** zero new required backend cost in slice one; no new managed service or provider credential is introduced.
- **Solo-developer suitability:** best available first step because it is narrow, testable locally, reversible and does not require operating a new backend.

## 3. Slice-one scope

### 3.1 Included product behavior

The approved first slice includes these member-visible capabilities:

1. **Accountless local use**
   - first open creates a product-local owner namespace;
   - one member per local vault; no multi-profile or multi-owner merge behavior;
   - no email, Google sign-in, Dutiva account or network dependency;
   - the vault is encrypted and isolated as Économie's own product vault;
   - optional member-enabled device app-lock/passkey hardening uses existing Dutiva platform patterns where supported, without pretending the lock is a substitute for vault encryption or backup recovery.

2. **Cash accounts**
   - chequing, savings, cash and credit-card accounts;
   - exact signed balances in minor units, including negative asset balances as valid manual-ledger states rather than overdraft refusals;
   - copy must consistently say these are member-maintained ledger balances, not live bank/issuer balances;
   - credit-limit and liability semantics;
   - optional member-selected default account as device-local convenience state; it never creates hidden account effects and imported legacy default flags remain inert provenance;
   - reconciliation timestamp behavior needed for edit/delete correctness;
   - account archiving rather than destructive deletion when history exists, with dependent active recurring rules blocking archive until paused/reassigned and archived dependencies blocking later rule reactivation;
   - core-owned exact account summaries where shown, never UI-local financial arithmetic;

3. **Budget categories**
   - category creation, rename, effective-dated monthly exact allocations and archive behavior with the same active-schedule dependency rule; the built-in uncategorized category is classification rather than automatically a budget envelope;
   - atomic budget-limit transfer between active same-currency categories as an explicit core operation over the allocation in effect for the member-chosen month forward, not account/money movement or UI-local arithmetic;
   - monthly budget use computed in the Rust core from exact local-calendar-month transactions, with explicit refund/net-credit semantics;
   - starter categories may be offered only after choosing semantic built-ins versus one-time localized user rows; no gamified reward system.

4. **Transactions**
   - expense, refund, income and transfer entries;
   - exact positive amount, currency, category where applicable, optional account, optional note, member-intended civil date and optional occurred-at instant only when real/legacy evidence exists;
   - active expense-scoped mood tagging with optional member-selected `planned`/`essential`/`treat`/`impulse` values; mood is never inferred from merchant, amount or model output and is impossible outside expense entries;
   - optional member-entered tax-review metadata (`pre-tax income`, `flagged for tax review` and bounded tax category) as classification/export facts only, never tax-engine behavior or tax advice;
   - arithmetic-expression amount entry and split/tax/tip quick helpers as input assistance only. Evaluation is core-owned exact decimal/rational arithmetic, never floating point; plain amounts must be exact to cents, and any helper/expression producing fractional cents requires explicit member-visible half-up rounding confirmation rather than silent rounding. Helpers adjust the amount being entered; they do not create multi-category split transactions or a tax engine;
   - transfer linkage without duplicate independent rows, using the strict asset/liability two-account delta matrix and exact stored source/destination effects;
   - edit and delete behavior that reverses only known exact account effects;
   - reconciliation may guide entry of missing backdated transactions or an explicit reconciliation-adjustment transaction with member-chosen type/category and no account effect; it never infers direction or creates adjustment rows automatically;
   - no inferred legacy account effect except through an explicit reviewed import rule.

5. **Recurring rules**
   - weekly, biweekly, semi-monthly and monthly schedules;
   - active/paused state and archive behavior that preserves generated-occurrence provenance;
   - automation-first logging of exact due occurrences: valid unambiguous occurrences auto-commit chronologically, including catch-up occurrences after the app was closed, while ambiguous/invalid occurrences become review items;
   - member-visible pause/disable control per rule, with durable occurrence-outcome rows rather than occurrences silently indistinguishable from missed occurrences;
   - exact period identity, occurrence provenance, deterministic operation identity and compare-checks that prevent duplicate logging after a schedule changed or a retry occurs;
   - no notification surface or recurring transfers in slice one.

6. **Home/activity/budget interface**
   - a small adaptive Flutter shell with bottom navigation on narrow layouts and navigation rail on wide layouts;
   - accounts, budget, activity, recurring and settings/data screens;
   - exact work state: local-only, encrypted backup present/absent, import result, recoverable failure;
   - no vague “online” indicator because slice one has no server.

7. **Backup/restore**
   - member-initiated encrypted backup export;
   - restore preview, exact validation, conflict refusal and atomic restore behavior;
   - restore is additive recovery: identical rows skip, conflicting keys refuse and absent rows never delete existing target data;
   - original backup files are never mutated;
   - restore/import evidence is recorded locally, while backup/export evidence uses two-stage receipts that distinguish generated bytes from a later confirmed platform save/share/discard outcome;
   - native backups contain canonical versioned JSON with full logical vault fidelity inside the approved AES-256-GCM/PBKDF2 envelope, bounded initially to 16 MiB with no separate row-count cap;
   - minimal deletion tombstones preserve anti-resurrection/recovery lineage without retaining private deleted row content;
   - a random product-local vault-instance identifier travels inside encrypted backup metadata: fresh restore adopts it, same-vault restore merges normally, and different-vault restore into non-empty data refuses unless the member explicitly confirms a ledger merge;
   - explicit erase-all-local-data behavior is required so accountless does not mean unable to leave; copy must distinguish local vault/key erasure from member-held backup files, which the app cannot and should not delete remotely.

8. **Human-readable export**
   - member-initiated export as one deterministic UTF-8 CSV with metadata, transaction and tax-review sections, generated in the core with exact decimal text rather than floating-point formatting;
   - deterministic ordering, RFC-4180 escaping, spreadsheet-formula-injection mitigation and human-readable operational columns without internal UUIDs;
   - clear plaintext-export warning and two-stage local receipt evidence distinguishing generated bytes from a later confirmed platform save/share/discard outcome;
   - export only: no CSV import, savings-goal export, Canadian tax engine or tax advice.

9. **KindBudget subset import**
   - copy-only import from KindBudget's encrypted local-document backup format and, where feasible, its encrypted signed-in record backup format;
   - supported collections: cash accounts, budget categories, transactions and recurring rules; debt-linked transaction rows may import only with debt fields as inert provenance, never active debt behavior;
   - after the member selects a backup and passphrase, exact valid rows and safe deterministic repairs import automatically where possible; malformed, conflicting or financially inconsistent rows are counted/reported/quarantined rather than blocking unrelated valid rows or being silently guessed;
   - unsupported collections and ineligible malformed rows are counted and reported, never silently dropped or partially guessed;
   - owner identifiers are never authorization or cross-product joinable provenance; multiple/different owners require one explicit warning/confirmation using only a vault-local privacy-preserving comparison mechanism;
   - exact category ids win; blank expense/refund categories use counted uncategorized repair; exact unique-name repairs apply automatically; duplicate/no-match categories become uncategorized with original labels preserved and counted rather than blocking the row;
   - accepted rows commit as one atomic import batch, with the resulting report and review items visible after commit;
   - the source app/backup remains unchanged, so rollback is simply not cutting over;
   - there is no automatic direct database migration: the member must first export a current encrypted backup from KindBudget because its local database is app-private; KindBudget's own 5,000-record backup cap means unusually large datasets may not have any complete supported migration artifact in slice one;
   - import reporting must show the backup snapshot time and post-import reconciliation guidance because balances are current only when that backup was exported; optional dry-run preview remains useful but is not a mandatory second approval for a clean import;

### 3.2 Excluded from slice one

These are explicitly out of scope even when KindBudget already prototypes them:

- AI coach, model-backed parsing, Smart Drop, receipt/media extraction and screen-glance behavior;
- Firebase Auth, Firestore, Firebase AI, Google Drive or any managed-backend expansion;
- cross-device sync, pairing, conflict sync or `dosync/1` implementation;
- bank/provider imports and external financial effects;
- payday planning, forecasts, registered-account modeling, Canadian tax engine and document recognition;
- debts, savings goals, impulse pauses, reminders, notifications, widgets and gamification/rewards;
- multi-party or multi-category split-transaction modeling; the promoted split helper only divides the amount currently being entered;
- hosted Intelligence integration or cross-product memory;
- production cutover, public release claims or migration of live user data without a separate approval.

Exclusions are sequencing decisions, not product rejection. Later slices may revisit them individually against the active ADRs.

## 4. Target architecture

### 4.1 Product/core boundary

Add a new product surface following ADR-0043's per-product rule:

- `economie` umbrella feature in `core/dutiva-core/Cargo.toml`;
- `core/dutiva-core/src/economie*.rs` for domain rules;
- `core/dutiva-core/src/economie_facade.rs` exposing only Économie's surface;
- `packages/dutiva_bridge/rust/src/api/economie.rs` for the Flutter adapter;
- `packages/dutiva_bridge/lib/economie.dart` as the product entry point;
- generated product-only bridge glue, mirroring the existing per-product pattern;
- `apps/economie/` as a thin Flutter client.

No Kotlin or TypeScript product rule becomes target architecture. KindBudget remains a transitional input under `apps/kindbudget/`.

### 4.2 Accountless opening

The current core's product facades mostly open against Supabase-shaped remotes. Économie slice one needs a first-class local opening mode:

- reuse the existing SQLCipher connection, key, file-permission, rekey and hardening infrastructure;
- introduce composable product-scoped schema/store composition for Économie now, rather than adding Économie tables to the legacy global linear migration chain;
- track schema versions in a namespaced migration-ledger table with product namespace, version, checksum and application time;
- leave existing products on their current linear migration chain until a separately evidenced migration slice;
- bind the existing offline/no-network remote internally rather than requiring Supabase URL/keys;
- expose no sign-in/sync methods on the Économie product surface;
- use `economie` as the product domain label wherever product isolation or diagnostics need one;
- do not weaken existing product account/session behavior.

This is scoped composition over shared storage hardening, not a second encryption/storage engine.

### 4.3 Exact money representation

Money rules must be stricter than “use decimal somewhere in the UI”:

- public core input accepts member-entered decimal text through one shared parsing path;
- canonical arithmetic uses exact minor units or exact fixed-precision decimal without binary floating point;
- calendar behavior is explicit-timezone behavior: platform bindings pass an IANA timezone into operations that need month boundaries, import conversion, reconciliation civil dates or “today”; the core does not read hidden ambient timezone state inside financial rules; native transactions store the member-intended civil date for display/month totals and store an occurred-at instant only when actually known, never a fabricated exact time for date-only input; recurring due dates are civil local dates rather than UTC instants, and period keys use the stored due civil date rather than hidden ambient timezone state;
- stored amounts are exact integer minor units or exact decimal text, with one documented conversion boundary;
- no `f32`, `f64`, JavaScript `number` arithmetic or model-produced numeric type participates in money calculation;
- every currency is explicit at the account/category/transaction boundary using a multi-currency-safe representation, even though slice-one domain admission is CAD-only;
- totals never mix currencies; future multi-currency activation must present currency-grouped totals rather than converting silently;
- legacy KindBudget backup rows receive a currency only after the member explicitly confirms the import attribution; CAD may be the presented default, but it is never silently assumed.

Recommended implementation representation: signed integer minor units inside the Économie domain after one exact parse, with decimal text only at input/output and backup boundaries. Build on the existing core `money.rs` English/French exact decimal parsing primitives rather than creating a second parser, while applying Économie-specific bounds. This preserves the fixed-precision decimal contract without introducing repeated decimal normalization bugs. The implementation review must prove this remains one conversion path.

### 4.4 Data model

Initial schema tables, subject to migration naming at implementation time:

- `economie_accounts`: stable id, name, type, currency, signed balance minor units, credit limit minor units, inert legacy default-account provenance, reconciliation cutoff instant plus reconciliation civil date, created/updated/archive state;
- `economie_categories`: stable id, user-entered name or built-in semantic key, icon/color keys, currency and created/updated/archive state, with no mutable all-history budget scalar;
- `economie_budget_allocations`: stable id, category reference, effective civil month, nullable exact limit minor units where no-row/no-limit and explicit zero are distinct, legacy provenance and created/updated state;
- `economie_transactions`: stable id, title, positive source amount minor units, currency, optional positive destination amount for future exact conversion transfers, category reference plus preserved category label, optional expense-scoped mood tag, note, civil occurred date plus optional occurred-at instant, entry type, account reference, exact account delta, transfer target, native recurring-occurrence provenance, optional structured reconciliation-adjustment provenance, tax/import provenance fields only where supported, created/updated state;
- `economie_recurring_rules`: stable id, title, amount, currency, entry type, category/account references, cadence, civil next-due date, active state, member-visible automation-enabled state, last logged period, anchor day, created/updated/archive state;
- `economie_recurring_occurrences`: stable id, recurring rule reference, civil period key, logged/skipped/review-required outcome, review reason, transaction provenance/deletion state and created state, with uniqueness per rule/period;
- `economie_operations`: local idempotency evidence for client operation ids, mutation kinds, canonical payload hashes and original mutation results;
- `economie_balance_effects`: append-only exact audit rows for post/edit/delete/reconciliation balance effects and reversals, committed atomically with the state mutation they describe;
- `economie_reconciliations`: append-only reconciliation history with account, prior/actual balances, signed difference, cutoff instant, reconciliation civil date and operation identity;
- `economie_backup_receipts` or equivalent local evidence rows for export/restore/import outcomes;
- `economie_vault_identity`: singleton random product-local vault-instance id used only for restore lineage/warnings;
- `economie_tombstones`: minimal subject table/id, deletion instant and operation evidence for deletable rows, without deleted private row content.

Schema must use the new composable migration-ledger infrastructure. Économie migrations are append-only within the `economie` namespace; corrections are new migrations and downgrades/newer unknown schemas refuse. Existing product migration files and linear `user_version` behavior remain unchanged in this slice.

### 4.5 Atomic invariants to port or improve

Port these behaviors as core-owned invariants, not UI conventions:

1. transaction creation, recurring-occurrence logging, operation receipt, balance-effect audit row and account-balance update commit in one SQLite transaction;
2. transaction edit reverses only a known previous account effect before applying the new exact effect;
3. transaction delete reverses only a known exact effect;
4. a pre/post-reconciliation boundary is never crossed by guessing a missing legacy delta;
5. new account-to-account transfer entries atomically affect both participating accounts through one durable record using the exact asset/liability source/destination delta matrix, while imported legacy one-sided transfers use only their stored exact primary-account effect;
6. recurring occurrence auto-commit/manual logging compares the expected behavior-bearing schedule state and exact period identity before writing, uses deterministic operation identity and never duplicates a retry;
7. category archive never invalidates historical transaction display;
8. member-initiated mutations carry client operation ids so UI/binding retries are idempotent; same-payload retries return the original result and conflicting reuse refuses;
9. account archive preserves history and prevents new writes;
10. backup restore either commits a validated unit or rolls it back; partial external-effect-style batches are not acceptable for a local-only restore;
11. every import produces deterministic counts, skipped/unsupported counts and stable refusal codes;
12. legacy income/transfer category sentinels never become fabricated spending-category foreign keys.

Where KindBudget's current behavior is weaker — for example category deletion versus historical coherence — the target should improve rather than copy the weakness. Deviations must be explicit in implementation review.

### 4.6 Backup format and cryptography

Use a versioned encrypted backup envelope. Recommended first implementation:

- preserve compatibility with KindBudget's passphrase-envelope shape where practical: strong passphrase requirement, random salt/nonce, authenticated encryption, bounded file size and authenticated header;
- use a distinct Économie magic/version so KindBudget and Économie backups are never confused;
- export a logical versioned row-level snapshot from one consistent database snapshot/read transaction with deterministic ordering/canonical serialization, never the live SQLCipher file;
- implement a separate KindBudget importer that understands both legacy magics/schemas where feasible: `KINDBUDGET-LOCAL-BACKUP-1` local-document backups and `KINDBUDGET-BACKUP-1` signed-in record backups, because the backup screen chooses by account mode and members may not know which they have;
- keep plaintext validation in memory bounded and zeroized where practical;
- reject wrong passphrase, truncation, unsupported version, oversized files, noncanonical financial values and tampering before any restore write;
- restore inside a transaction with a preflight backup/copy or complete rollback evidence.

Because the product is accountless, the passphrase backup is the primary recovery artifact: loss of the platform secure-store key, browser site data or device otherwise makes the local vault unrecoverable. First-run/settings UX must make that boundary understandable without fear-driven copy.

Exact crate/provider choices must follow existing repository cryptography conventions and dependency review. Do not invent a second long-term backup cryptography design if an existing platform primitive already fits.

### 4.7 Browser and platform behavior

The app is same-code Flutter across native/desktop/browser form factors, but slice-one claims must remain evidence-scoped:

- browser support work begins in the same app rather than as a rewrite;
- vault durability, OPFS/IndexedDB behavior, locking, storage eviction and recovery must be validated before browser persistence claims are made;
- unsupported or degraded browser behavior gets explicit bilingual wording;
- targeted real-browser automation is required; physical-device testing remains targeted rather than a universal pre-deployment gate.

## 5. Source mapping from KindBudget

The exact field/test/platform inventory is in [Économie slice-one implementation inventory](economie-slice-one-inventory.md); this section keeps the strategic mapping.

### 5.1 Port as design/test inputs

Use these as primary references:

- `apps/kindbudget/app/src/main/java/com/example/data/PersonalMoneyModels.kt` — account types, exact balance deltas, reconciliation-aware edit behavior, recurring cadence model;
- `apps/kindbudget/app/src/main/java/com/example/data/local/LocalKindBudgetRepository.kt` — atomic write order and duplicate/evidence expectations;
- `apps/kindbudget/app/src/main/java/com/example/data/local/LocalFinanceStore.kt` — durable document/outbox concepts, but not the document-store shape itself;
- `apps/kindbudget/app/src/main/java/com/example/data/local/LocalFinanceBackupCodec.kt` — backup validation, canonical payload strictness, owner binding and bounded file behavior;
- `apps/kindbudget/app/src/main/java/com/example/data/PassphraseBackupCrypto.kt` — passphrase-envelope reference;
- `BudgetMoneyTest`, `BudgetingModelsAndMathTest`, `PersonalMoneyFeaturesTest`, `LocalAccountRepositoriesTest`, `LocalFinanceStoreTest`, `LocalKindBudgetRepositoryBehaviorTest` and backup codec/repository tests — expected behavior corpus.

### 5.2 Do not port structurally

Do not copy into target implementation:

- Firestore document paths, security-rule assumptions or server timestamps;
- Firebase/Google authentication or AI dependencies;
- Kotlin/Room repository interfaces as target architecture;
- Android-only UI/state-management structure;
- reward/gamification or engagement mechanics;
- plaintext cloud sync behavior;
- model numeric money fields as money authority.

### 5.3 Preserve for later evaluation

Do not discard these merely because slice one excludes them:

- `dosync/1` encrypted immutable operation-batch design;
- device pairing/revocation and conflict-preservation concepts;
- calm/coach interaction research;
- payday/forecast/registered-account modeling;
- local backup validation depth;
- CSV/human-readable transaction and tax-summary export behavior, now promoted into slice one as exact plaintext export generation without Canadian tax-engine or tax-advice claims;
- accessibility/low-stimulation behavior.

They become inputs to later explicitly scoped slices.

## 6. Migration and rollback posture

Slice one creates a new product vault and never writes back to KindBudget. Therefore:

- KindBudget remains the authoritative source for any existing transitional data during slice one;
- import is copy-only, merge-only and repeatable only through explicit idempotent behavior: identical rows skip, conflicting legacy rows are reported/refused rather than overwritten, target-owned tombstones block silent resurrection, and absent/tombstoned KindBudget source rows never delete target rows; valid rows may auto-commit without a second preview approval, while owner mismatch remains a narrow confirmation checkpoint; native restore remains stricter and refuses the whole restore on conflict, while native tombstones are restored as lineage rather than deletion instructions;
- import inserts historical rows without replaying account effects because source account balances are already current;
- rollback means deleting or ignoring the new Économie vault, not reversing shared production state;
- no transitional user is cut over by this slice;
- if partial or unsupported backup collections exist, the import receipt names them and the original backup remains the recovery artifact;
- no live database file is synchronized or exported as synchronization.

A later production cutover needs separate approval after complete feature-parity scope, migration rehearsal, restore evidence and user-facing rollback language exist.

## 7. Validation plan

### 7.1 Core gates

For the core/domain PRs:

- `cargo fmt --check`;
- `cargo clippy --all-targets -- -D warnings` for affected crates;
- `cargo test -p dutiva-core --no-default-features --features economie`;
- `cargo check -p dutiva-core --no-default-features --features economie` on native;
- wasm product-feature check once the feature exists;
- `tool/check_product_features.sh economie` after the product shard is registered.

### 7.2 Binding/app gates

For binding and Flutter PRs:

- product-only `dutiva_bridge` cargo check with `economie`;
- `dutiva-uniffi` product feature check if a native surface is generated;
- generated binding parity checks;
- `dart format --set-exit-if-changed` for affected Dart files;
- `flutter analyze` and `flutter test` for `apps/economie` and affected packages;
- bilingual string catalogue checks and wording checks;
- browser automation for vault/open/backup/restore flows once browser persistence is claimed.

### 7.3 Required behavioral evidence

The slice is not complete merely because code compiles. Evidence must cover:

1. exact decimal/major-minor parsing across English and French input shapes;
2. no floating-point money arithmetic in the core implementation;
3. account-balance effects for expense/refund/income/transfer on asset and liability accounts;
4. edit/delete across reconciliation boundaries, reconciliation-adjustment/no-balance-effect behavior and refusal rather than guessing;
5. recurring duplicate prevention after retry, schedule mutation, automatic catch-up and process interruption;
6. client operation-id idempotency for double-tap/binding/process retries;
7. arithmetic expressions and split/tax/tip helpers across English/French numeric forms, including exact results, rejected invalid input and explicit fractional-cent rounding confirmation;
8. effective-dated allocation history plus atomic budget-limit transfer idempotency, same-currency validation and rollback;
9. SQLite transaction rollback on injected failure;
10. backup wrong-passphrase, non-ASCII passphrase compatibility, truncation, tamper, oversize, unsupported-version and vault-identity-mismatch refusals;
11. backup/restore round-trip equality for supported records, including minimal tombstone lineage and fresh/same-vault/different-vault identity behavior;
12. restore rollback on injected failure;
13. import idempotency, no historical-balance replay, unsupported/malformed-row counting, owner-warning confirmation, exact category-repair outcomes, atomic direct-apply revalidation, atomic accepted-batch behavior and explicit currency attribution;
14. vault isolation from other product namespaces;
15. member-facing erasure removes vault/key/browser artifacts through the platform lifecycle rather than merely hiding or deleting rows inside an open vault;
16. English/French copy parity, both themes, narrow/wide layouts and reduced-motion behavior;
17. browser persistence/degraded-state evidence before any browser durability claim;
18. measured backup/export/import time and memory at representative data sizes, including passphrase KDF cost and large-history paging behavior;
19. exact CSV export ordering, decimal formatting, escaping/formula mitigation, tax-review aggregate correctness and generated-versus-confirmed-save receipt separation;
20. optional app-lock/passkey behavior on supported platforms, including launch/return coverage, unsupported-browser honesty and passkey/key-loss wording.

Evidence belongs in `docs/validation/economie-slice-one.md` once implementation exists, with machine-checkable vectors where practical.

## 8. Execution batches

These batches should be sequential and separately reviewable. They are not authorization to implement until this plan is approved.

### Batch 1 — core domain foundation

- add the `economie` feature and schema migration;
- implement exact-money parsing/storage/domain types;
- complete the AES-GCM/PBKDF2 compatibility and native-backup cryptography crate review before backup implementation;
- implement composable schema/store infrastructure, accounts, categories, transactions, recurring-rule automation, active mood validation, budget-limit transfer and exact amount-expression/helper evaluation;
- add exhaustive unit tests and injected-failure rollback tests;
- no UI and no generated public release claims.

### Batch 2 — product facade and bindings

- add `EconomieCore`;
- expose only local product methods needed by slice one;
- implement native encrypted logical backup/export/restore and exact human-readable CSV generation in the core and facade before the shell can be treated as a usable ledger, because backup is the primary accountless recovery mechanism;
- add Flutter bridge product surface and generated glue;
- prepare product feature composition without prematurely registering app-surface guards that require scaffolding which does not exist yet;
- add UniFFI surface only if a native client is actually part of the slice; otherwise explicitly defer it.

### Batch 3 — Flutter shell foundation

- create `apps/economie/` with the complete product scaffolding expected by isolation/build guards;
- register product feature shards/gates in the same batch as that scaffolding, or explicitly keep the product unregistered until scaffolding exists;
- implement adaptive navigation and the base accounts/categories/transactions/recurring/settings/data screens;
- create the complete product scaffolding required by the repository guards rather than registering a partial app that static isolation checks cannot prove;
- add `packages/dutiva_l10n/lib/economie.dart` catalogue entries with EN/FR parity;
- use shared design/accessibility/vault packages;
- represent built-in categories/states by stable semantic keys localized through the EN/FR catalogue rather than hardcoded English database copy; seed the uncategorized semantic category without treating `General` as user-entered truth;
- keep all rules behind the core facade and test screens against a fake core.

### Batch 4 — promoted interaction and platform features

Because the founder promoted all seven optional features, land them as a separately reviewable completion batch rather than hiding them inside the first shell:

- active mood tagging/display/filtering and optional tax-review metadata input;
- arithmetic-expression input plus split/tax/tip helper UI using only core evaluation;
- budget-limit transfer UX;
- default-account convenience selection;
- human-readable CSV export UI and plaintext-export warning/receipt flow;
- optional app-lock/passkey hardening with platform capability evidence;
- browser persistence/degraded-state evidence needed before any browser durability claim.

### Batch 5 — KindBudget import

- implement the KindBudget supported-subset importer on top of the already validated native backup/restore path;
- implement automatic valid-row admission, optional dry-run preview, import/review receipts and post-import reconciliation guidance;
- publish machine-readable vectors and validation evidence;
- no automatic sync or network dependency.

### Batch 6 — current-truth and evidence closeout

- update wiki/current implementation documentation;
- write `docs/validation/economie-slice-one.md`;
- update this plan's status from active implementation to implemented-in-part or supersede it with the next slice;
- only then decide whether slice two is budgeting breadth, backup hardening, pairing/sync research or assistant integration.

## 9. Repository integration points

Expected files/areas, not an exhaustive diff prescription:

- `core/dutiva-core/Cargo.toml` — feature composition;
- `core/dutiva-core/src/lib.rs` — module/facade exports;
- `core/dutiva-core/src/migrations/` — schema;
- `core/dutiva-core/src/economie*.rs` — domain/facade;
- `packages/dutiva_bridge/rust/Cargo.toml` and `src/api/economie.rs` — adapter;
- `packages/dutiva_bridge/lib/economie.dart` and generated glue — Flutter surface;
- `bindings/uniffi/` — only if native clients are in scope;
- `tool/check_product_features.sh`, `tool/gen_economie_bridge.sh` and related product-surface guards — product isolation evidence;
- `packages/dutiva_l10n/lib/economie.dart` — bilingual catalogue;
- `apps/economie/` — thin client;
- `docs/wiki/` — current behavior after implementation, not before;
- `docs/validation/` — evidence after implementation.

## 10. Cross-layer dependencies and consequences

| Layer | Slice-one consequence | Dependency or risk controlled |
|---|---|---|
| Core/domain | New `economie` feature owns exact-money rules; no product rule may move into Flutter. | Prevents another Kotlin/UI reimplementation and creates the reusable migration pattern. |
| Storage | Reuses SQLCipher hardening through composable product-scoped schema/store composition; no live database-file sync. | Keeps encrypted local structured storage canonical without further global schema coupling. |
| Identity/privacy | Accountless local owner; no hosted identity, telemetry identifier or cross-product vault. | Avoids premature identity-provider selection and preserves product isolation. |
| Backend/sync | No backend capability is activated; exact-operation sync is deferred. | Avoids building a wrong sync clone before the Library/protocol work settles. |
| AI/autonomy | No assistant surface and no model authority. | AI remains central, but ADR-0047 authority design is not rushed by this slice. |
| Client/platform | New thin Flutter app uses shared design/l10n/vault packages. | Creates browser/native parity path, but browser claims remain evidence-gated. |
| Operations/cost | No new backend service, database, provider credential or recurring infrastructure cost. | Best solo-developer operational posture; validation cost is local automation. |
| Documentation/evidence | Plan is accepted active execution documentation; current truth and validation update only after implementation. | Prevents aspirational architecture from being mistaken for implementation truth. |
| Deployment | No production deployment or public release decision. | Avoids coupling this migration slice to the unresolved hosting topology. |

## 11. Alternatives considered

1. **Whole KindBudget migration first** — rejected: too broad for a solo developer, mixes exact ledger data with AI, Firebase, planning, notifications and gamification, and would hide the riskiest decisions inside a large rewrite.
2. **Intelligence first** — rejected for first slice: strategically important but much harder because Nova's plaintext sync/action architecture must be replaced and ADR-0047 authority infrastructure is not yet proven.
3. **Backend/sync-first Économie** — rejected: pairing, exact-operation admission, conflict evidence and object-storage capability boundaries are not yet concrete enough; building them now would likely copy `dosync/1` prematurely.
4. **UI-first prototype** — rejected: a thin client without the Rust domain core would recreate the transitional fragmentation this migration is meant to end.
5. **No KindBudget import in slice one** — possible fallback if backup/import complexity grows, but not recommended because copy-only import is the safest evidence that migration semantics are real rather than aspirational. If descoped, the core ledger remains the slice and import becomes Batch 5b.

## 12. Main implementation risks

- **Schema overreach:** trying to model every KindBudget collection at once would defeat the slice. Mitigation: fail clearly on unsupported import collections and keep later features out of the schema until their slices exist.
- **Hidden floating-point money:** UI or AI boundaries can reintroduce numeric money. Mitigation: core parsing/property tests plus a source scan for forbidden money arithmetic.
- **Backup false confidence:** a backup that cannot restore under interruption is worse than no claim. Mitigation: restore drills, corrupted-input vectors and injected-failure rollback tests before the feature is called complete.
- **Browser overclaim:** same-code compilation does not prove durable encrypted browser storage. Mitigation: explicit capability matrix and no browser persistence claim until evidence exists.
- **Reactive architecture drift:** adding product methods directly to monolithic compatibility surfaces would weaken per-product isolation. Mitigation: product-feature shards and generated-surface checks before merge.
- **Partial product registration:** registering Économie in hardcoded guards before its app/browser/native scaffolding exists would create either false failures or pressure to weaken checks. Mitigation: registration and scaffolding land atomically, or the product stays explicitly unregistered until Batch 3.

## 13. Founder decision outcomes

The implementation inventory contains the detailed subchoices. Founder review has resolved these eight decision clusters:

1. **Identity and platform surface:** approved as written: use `economie` for code identifiers and `Dutiva Économie` for display; Flutter/frb is required; defer native UniFFI unless a real companion surface is in scope; implement browser support without durability/security claims until browser evidence exists.
2. **Money and account boundaries:** approved with amendment: use a multi-currency-safe schema/API but admit only CAD in slice-one behavior; preserve ordinary-entry and transfer/card-payment ceiling distinctions; make account type/currency immutable after creation; reject new future-dated ordinary entries unless a real pending-entry model is later designed. Cross-currency transfer/conversion, exponent registries and non-CAD activation remain later explicit design work.
3. **Calendar and reconciliation:** approved as written: store member-intended civil transaction dates alongside optional real/legacy instants without fabricating time for date-only entries, store recurring due occurrences as civil dates, store reconciliation civil dates alongside cutoff instants and surface/refuse ambiguous same-day date-only ordering rather than silently trusting synthetic noon instants; Batch 1 later amended recurring occurrence behavior toward guarded automation.
4. **Feature scope:** approved with amendment: active mood UX, arithmetic-expression entry, split/tax/tip helpers, budget-limit transfers, default-account selection, app-lock/passkey hardening and human-readable export are all promoted into slice one. Use archive rather than destructive account/category deletion and refuse archive while active recurring rules still depend on the item. The promoted split helper is input assistance only; multi-party/multi-category split transactions remain out of scope.
5. **Budget presentation:** approved with amendment: keep exact signed net arithmetic internally; make refund-heavy net credit, overspend, positive-room aggregation and the omitted whole-month-plan cap explicit in copy rather than hiding them through clamping. Budget limits use effective-dated allocations rather than KindBudget’s mutable scalar or month-specific allocation copies, so later changes do not silently rewrite historical budget interpretation.
6. **Backup and recovery:** approved with amendment: use a compatibility-oriented passphrase envelope for KindBudget import but a distinct logical versioned Économie format for native backup; treat encrypted backup/restore as the slice-one recovery mechanism; choose native size/row limits only after measurement; include minimal deletion tombstones from the first schema; and use random product-local vault-instance identity so restore cannot silently merge different ledgers.
7. **KindBudget import breadth and repair policy:** approved balanced policy: support both legacy backup formats where feasible; preserve debt linkage only as inert provenance; warn/require confirmation when owner identifiers differ without persisting raw identities; exact category ids win, blank expense/refund rows use counted uncategorized repair, exact unique-name repairs apply automatically, and duplicates/no matches become counted uncategorized repairs with original labels preserved rather than blocking import.
8. **Reconciliation and adjustment UX:** approved explicit reviewed adjustment flow: reconcile exact balance/cutoff first, explain the signed difference, then let the member enter missing backdated transactions or an explicit no-account-effect reconciliation adjustment with chosen type/category. Do not recreate KindBudget's automatic unlinked adjustment transaction or infer direction.

### 13.1 Batch 1 implementation-shaping decisions

Batch 1 founder design review subsequently approved these amendments:

- exact ledger amounts use integer minor units internally; exact decimal/rational arithmetic is boundary/helper machinery only;
- Économie introduces composable product-scoped schema/store composition now, but existing products remain on the legacy linear migration chain until separately migrated;
- schema versions use a namespaced SQL migration-ledger table rather than the single global `user_version` in the new composition;
- the balance model is a pragmatic exact ledger: stored member-maintained balances, exact signed deltas, atomic writes and immutable correction/reversal audit rows; full event sourcing was rejected as overcomplex and poorly matched to lossy KindBudget migration evidence;
- `economie_operations` idempotency/receipts and `economie_balance_effects` financial audit rows are separate tables committed atomically with mutations;
- imported rows use deterministic logical legacy-row ids derived from collection plus logical source row id, with fixture evidence still required for cross-format identity stability;
- exact recurring due and catch-up occurrences auto-commit chronologically when valid and unambiguous; ambiguous occurrences become review items without blocking unrelated valid occurrences;
- legacy recurring `autoLogEnabled` values are provenance only; because false was the source default rather than reliable opt-out evidence, exact imported rules default automation-on with visible pause control;
- transfers use the strict type-based two-account matrix and store both exact resulting deltas as audit evidence;
- reconciliation uses a dedicated append-only history table with prior/actual balances, signed difference, cutoff instant, civil date and operation identity;
- platform bindings pass explicit IANA timezone context into calendar-sensitive core operations;
- deterministic automation is permissive where exact/reversible, while different-owner imports retain one narrow warning/confirmation and reconciliation still requires the member-supplied actual balance. Ambiguous import categories become counted uncategorized repairs with original labels preserved rather than blocking migration; malformed or financially inconsistent rows remain quarantined.

### 13.2 Batch 2 facade, backup and export design decisions

Batch 2 founder design review approved these implementation-shaping decisions:

- native backup plaintext inside the encrypted envelope is canonical versioned JSON with exact values and deterministic ordering; CBOR and compression are not introduced before measurements justify them;
- native backups carry full logical vault fidelity: domain rows, operation receipts, balance-effect audit rows, reconciliation history, recurring occurrence outcomes, tombstones, vault identity and historical artifact/import receipts. The artifact currently being generated cannot include its own completed receipt;
- native backup files are initially capped at 16 MiB with no separate row-count cap; export/restore fail closed before unbounded allocation and benchmarks must prove practical cost before release claims;
- deletion tombstones cover destructively deleted transactions in slice one. Accounts, categories and recurring rules archive rather than destructively delete, so they do not need separate tombstone subjects yet;
- human-readable export is one exact CSV containing metadata, transaction rows and tax-review aggregate sections, with optional inclusive civil-date bounds and exact decimal text;
- CSV transaction columns are human-readable operational facts rather than internal machine identifiers: date, optional exact UTC time, title, entry type, currency, amount, account/effect, transfer destination/effect, current category, original imported-category provenance when present, mood, tax metadata, reconciliation-adjustment marker and note;
- category id is classification truth: linked history, recurring rules, budgets and CSV exports show current category names after rename, while preserved imported/original labels remain provenance/fallback only;
- archived items are unavailable for new entries/pickers, remain visible in history/backups/exports and can be browsed/restored in management surfaces. Archived accounts are excluded from primary current totals, but nonzero archived balances are separately disclosed rather than hidden;
- transaction history uses stable cursor/keyset pages with optional civil-date/account/category/type filters; small reference lists (accounts, categories, recurring rules and review items) remain bounded full lists with explicit active/archived visibility;
- backup and CSV artifacts use generated-then-confirmed receipts: byte generation creates a local generated artifact receipt, and the platform later records save/share/discard/failure so a cancelled save dialog is never represented as a completed recovery backup.

Implementation invariants that are already required by the target architecture — exact money, deterministic ids, mutation idempotency, serialized writes, category-id authority, no sync/server/assistant surface and evidence-gated browser claims — are not optional founder decisions.

## 14. Explicit non-decisions

This plan does not decide:

- the complete public Économie feature set;
- whether KindBudget is archived, hidden or maintained;
- production migration/cutover for existing users;
- bank/provider integration;
- cross-device sync protocol or provider;
- whether local client operation ids become part of a future sync protocol or remain local-only idempotency evidence;
- assistant/model provider or autonomy behavior;
- deployment topology or public marketing claims.

## 15. Success criteria

Slice one is successful when a person can, in a validated build:

1. open Économie without an account;
2. create accounts/categories and record exact-money transactions offline;
3. manage recurring rules with exact automatic catch-up and no duplicate logging;
4. use active mood tags, exact amount-entry helpers, budget-limit transfers, a default-account preference and explicit reconciliation corrections without hidden financial effects;
5. export an encrypted backup, restore it correctly and produce exact human-readable CSV exports;
6. import the supported KindBudget subset with exact counts and no source mutation;
7. use the interface in English or French, light or dark, narrow or wide layouts;
8. understand that the product is local-only, manually maintained rather than live bank truth, and which data is not yet migrated;
9. do all of the above without Firebase/Supabase/managed-backend expansion, floating-point money, merged product data or unverified claims.
