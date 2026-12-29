# Économie slice one: local exact-money ledger foundation

**Status:** draft for founder review, 2026-12-28; not implementation authorization  
**Next review:** before any Économie implementation, provider selection, migration/cutover or public product claim  
**Decision records:** [ADR-0043](../adr/0043-platform-public-surface.md), [ADR-0044](../adr/0044-experience-accessibility.md), [ADR-0045](../adr/0045-local-first-storage-backend.md), [ADR-0046](../adr/0046-identity-privacy-security.md), [ADR-0047](../adr/0047-ai-speech-autonomy.md), [ADR-0056](../adr/0056-product-consolidation.md)  
**Audit input:** [transitional-app audit](transitional-apps-audit.md), [implementation inventory](economie-slice-one-inventory.md) and [Imported personal apps](../wiki/Imported-personal-apps.md)
**Implementation status:** no Économie implementation exists yet

This plan defines the first implementation migration slice for Dutiva Économie. It is deliberately narrower than a KindBudget product rewrite. Its purpose is to prove the canonical local-first migration pattern on the lowest-risk durable financial data before AI, sync, provider integrations or broad product behavior are migrated.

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

The first slice includes only these member-visible capabilities:

1. **Accountless local use**
   - first open creates a product-local owner namespace;
   - one member per local vault; no multi-profile or multi-owner merge behavior;
   - no email, Google sign-in, Dutiva account or network dependency;
   - the vault is encrypted and isolated as Économie's own product vault.

2. **Cash accounts**
   - chequing, savings, cash and credit-card accounts;
   - exact signed balances in minor units;
   - credit-limit and liability semantics;
   - reconciliation timestamp behavior needed for edit/delete correctness;
   - account archiving rather than destructive deletion when history exists, with dependent active recurring rules blocking archive until paused/reassigned;
   - core-owned exact account summaries where shown, never UI-local financial arithmetic;

3. **Budget categories**
   - category creation, rename, monthly exact limit, archive behavior with the same active-schedule dependency rule;
   - budget-limit transfer between categories only if retained as an explicit core operation;
   - monthly budget use computed in the Rust core from exact local-calendar-month transactions, with explicit refund/net-credit semantics;
   - starter categories may be offered, but no gamified reward system.

4. **Transactions**
   - expense, refund, income and transfer entries;
   - exact positive amount, currency, category where applicable, optional account, optional note, and member-intended civil date plus exact occurred-at instant; mood input is excluded unless separately promoted from import-provenance preservation;
   - transfer linkage without duplicate independent rows;
   - edit and delete behavior that reverses only known exact account effects;
   - no inferred legacy account effect except through an explicit reviewed import rule.

5. **Recurring rules**
   - weekly, biweekly, semi-monthly and monthly schedules;
   - active/paused state;
   - manual logging or skipping of a due occurrence;
   - exact period identity and compare-checks that prevent duplicate logging after a schedule changed;
   - no background auto-logging, notifications or recurring transfers in slice one.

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
   - restore/import evidence is recorded locally, while export evidence distinguishes generated bytes from confirmed platform file save;
   - explicit erase-all-local-data behavior is required so accountless does not mean unable to leave.

8. **KindBudget subset import**
   - copy-only import from KindBudget's encrypted local-document backup format and, where feasible, its encrypted signed-in record backup format;
   - supported collections: cash accounts, budget categories, transactions and recurring rules;
   - unsupported collections and ineligible malformed rows are counted/previewed and reported, never silently dropped or partially guessed;
   - accepted rows commit as one atomic import batch after explicit confirmation;
   - the source app/backup remains unchanged, so rollback is simply not cutting over;
   - there is no automatic direct database migration: the member must first export a current encrypted backup from KindBudget because its local database is app-private;
   - import preview must show the backup snapshot time and post-import reconciliation guidance because balances are current only when that backup was exported;

### 3.2 Excluded from slice one

These are explicitly out of scope even when KindBudget already prototypes them:

- AI coach, model-backed parsing, Smart Drop, receipt/media extraction and screen-glance behavior;
- Firebase Auth, Firestore, Firebase AI, Google Drive or any managed-backend expansion;
- cross-device sync, pairing, conflict sync or `dosync/1` implementation;
- bank/provider imports and external financial effects;
- payday planning, forecasts, registered-account modeling, Canadian tax engine and document recognition;
- debts, savings goals, impulse pauses, reminders, notifications, widgets and gamification/rewards;
- arithmetic-expression amount entry and split/tax/tip quick helpers, unless the founder explicitly promotes that exact-input feature into slice one;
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

- construct the encrypted store with the existing SQLCipher infrastructure;
- bind the existing offline/no-network remote internally rather than requiring Supabase URL/keys;
- expose no sign-in/sync methods on the Économie product surface;
- use `economie` as the product domain label wherever product isolation or diagnostics need one;
- do not weaken existing product account/session behavior.

This is an adapter addition in the core, not a new storage engine.

### 4.3 Exact money representation

Money rules must be stricter than “use decimal somewhere in the UI”:

- public core input accepts member-entered decimal text through one shared parsing path;
- canonical arithmetic uses exact minor units or exact fixed-precision decimal without binary floating point;
- calendar behavior is explicit-timezone behavior: month boundaries and “today” use the member/device timezone supplied across the binding; native transactions store the member-intended civil date for display/month totals alongside the exact occurred-at instant for ordering/reconciliation; recurring due dates are civil local dates rather than UTC instants, and period keys use one consistent civil-date rule rather than hidden ambient state or KindBudget's mixed local-monthly/UTC-weekly keys;
- stored amounts are exact integer minor units or exact decimal text, with one documented conversion boundary;
- no `f32`, `f64`, JavaScript `number` arithmetic or model-produced numeric type participates in money calculation;
- every currency is explicit at the account/transaction boundary;
- totals never mix currencies;
- legacy KindBudget backup rows receive a currency only after the member explicitly confirms the import attribution; CAD may be the presented default, but it is never silently assumed.

Recommended implementation representation: signed integer minor units inside the Économie domain after one exact parse, with decimal text only at input/output and backup boundaries. Build on the existing core `money.rs` English/French exact decimal parsing primitives rather than creating a second parser, while applying Économie-specific bounds. This preserves the fixed-precision decimal contract without introducing repeated decimal normalization bugs. The implementation review must prove this remains one conversion path.

### 4.4 Data model

Initial schema tables, subject to migration naming at implementation time:

- `economie_accounts`: stable id, name, type, currency, signed balance minor units, credit limit minor units, default flag, reconciliation timestamp, created/updated/archive state;
- `economie_categories`: stable id, name, icon/color keys, monthly limit minor units, created/updated/archive state;
- `economie_transactions`: stable id, title, positive amount minor units, currency, category reference plus preserved category label, optional expense-scoped mood tag, note, civil occurred date plus exact occurred-at instant, entry type, account reference, exact account delta, transfer target, tax/import provenance fields only where supported, created/updated state;
- `economie_recurring_rules`: stable id, title, amount, currency, entry type, category/account references, cadence, civil next-due date, active state, last logged period, anchor day, created/updated state;
- `economie_backup_receipts` or equivalent local evidence rows for export/restore/import outcomes.

Schema must use the existing migration chain. At the time of writing, migration `0082_shelf_backup.sql` is the latest, so the first Économie migration is expected to be `0083_*`, subject to rebase if another migration lands first.

### 4.5 Atomic invariants to port or improve

Port these behaviors as core-owned invariants, not UI conventions:

1. transaction creation, recurring-occurrence logging and account-balance update commit in one SQLite transaction;
2. transaction edit reverses only a known previous account effect before applying the new exact effect;
3. transaction delete reverses only a known exact effect;
4. a pre/post-reconciliation boundary is never crossed by guessing a missing legacy delta;
5. new account-to-account transfer entries atomically affect both participating accounts through one durable record using the exact asset/liability source/destination delta matrix, while imported legacy one-sided transfers use only their stored exact primary-account effect;
6. recurring occurrence logging compares the expected schedule state and exact period identity before writing;
7. category archive never invalidates historical transaction display;
8. member-initiated mutations carry client operation ids so UI/binding retries are idempotent; same-payload retries return the original result and conflicting reuse refuses;
9. account archive preserves history and prevents new writes;
10. backup restore either commits a validated unit or rolls it back; partial external-effect-style batches are not acceptable for a local-only restore;
11. every import produces deterministic counts, skipped/unsupported counts and stable refusal codes.

Where KindBudget's current behavior is weaker — for example category deletion versus historical coherence — the target should improve rather than copy the weakness. Deviations must be explicit in implementation review.

### 4.6 Backup format and cryptography

Use a versioned encrypted backup envelope. Recommended first implementation:

- preserve compatibility with KindBudget's passphrase-envelope shape where practical: strong passphrase requirement, random salt/nonce, authenticated encryption, bounded file size and authenticated header;
- use a distinct Économie magic/version so KindBudget and Économie backups are never confused;
- export a logical versioned row-level snapshot with deterministic ordering/canonical serialization, never the live SQLCipher file;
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
- accessibility/low-stimulation behavior.

They become inputs to later explicitly scoped slices.

## 6. Migration and rollback posture

Slice one creates a new product vault and never writes back to KindBudget. Therefore:

- KindBudget remains the authoritative source for any existing transitional data during slice one;
- import is copy-only, merge-only and repeatable only through explicit idempotent behavior: identical rows skip, conflicting keys refuse, and absent/tombstoned source rows never delete target rows;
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
4. edit/delete across reconciliation boundaries, including refusal rather than guessing;
5. recurring duplicate prevention after retry and after schedule mutation;
6. client operation-id idempotency for double-tap/binding/process retries;
7. SQLite transaction rollback on injected failure;
8. backup wrong-passphrase, non-ASCII passphrase compatibility, truncation, tamper, oversize and unsupported-version refusals;
9. backup/restore round-trip equality for supported records;
10. restore rollback on injected failure;
11. import idempotency, no historical-balance replay, unsupported/malformed-row counting, atomic accepted-batch behavior and explicit currency attribution;
12. vault isolation from other product namespaces;
13. erase-all-local-data removes vault/key/browser artifacts rather than merely hiding rows;
14. English/French copy parity, both themes, narrow/wide layouts and reduced-motion behavior;
15. browser persistence/degraded-state evidence before any browser durability claim.
16. measured backup/export/import time and memory at representative data sizes, including passphrase KDF cost and large-history paging behavior.

Evidence belongs in `docs/validation/economie-slice-one.md` once implementation exists, with machine-checkable vectors where practical.

## 8. Execution batches

These batches should be sequential and separately reviewable. They are not authorization to implement until this plan is approved.

### Batch 1 — core domain foundation

- add the `economie` feature and schema migration;
- implement exact-money parsing/storage/domain types;
- implement accounts, categories, transactions and recurring-rule operations;
- add exhaustive unit tests and injected-failure rollback tests;
- no UI and no generated public release claims.

### Batch 2 — product facade and bindings

- add `EconomieCore`;
- expose only local product methods needed by slice one;
- add Flutter bridge product surface and generated glue;
- prepare product feature composition without prematurely registering app-surface guards that require scaffolding which does not exist yet;
- add UniFFI surface only if a native client is actually part of the slice; otherwise explicitly defer it.

### Batch 3 — Flutter shell

- create `apps/economie/` with the complete product scaffolding expected by isolation/build guards;
- register product feature shards/gates in the same batch as that scaffolding, or explicitly keep the product unregistered until scaffolding exists;
- implement adaptive navigation, accounts/categories/transactions/recurring/settings/data screens;
- create the complete product scaffolding required by the repository guards rather than registering a partial app that static isolation checks cannot prove;
- add `packages/dutiva_l10n/lib/economie.dart` catalogue entries with EN/FR parity;
- use shared design/accessibility/vault packages;
- keep all rules behind the core facade and test screens against a fake core.

### Batch 4 — backup and import

- implement Économie encrypted backup/export/restore;
- implement the KindBudget supported-subset importer;
- publish machine-readable vectors and validation evidence;
- no automatic sync or network dependency.

### Batch 5 — current-truth and evidence closeout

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
| Storage | Uses existing SQLCipher store and migration chain; no live database-file sync. | Keeps encrypted local structured storage canonical; schema growth must remain product-scoped. |
| Identity/privacy | Accountless local owner; no hosted identity, telemetry identifier or cross-product vault. | Avoids premature identity-provider selection and preserves product isolation. |
| Backend/sync | No backend capability is activated; exact-operation sync is deferred. | Avoids building a wrong sync clone before the Library/protocol work settles. |
| AI/autonomy | No assistant surface and no model authority. | AI remains central, but ADR-0047 authority design is not rushed by this slice. |
| Client/platform | New thin Flutter app uses shared design/l10n/vault packages. | Creates browser/native parity path, but browser claims remain evidence-gated. |
| Operations/cost | No new backend service, database, provider credential or recurring infrastructure cost. | Best solo-developer operational posture; validation cost is local automation. |
| Documentation/evidence | Plan stays a draft until approved; current truth and validation update only after implementation. | Prevents aspirational architecture from being mistaken for implementation truth. |
| Deployment | No production deployment or public release decision. | Avoids coupling this migration slice to the unresolved hosting topology. |

## 11. Alternatives considered

1. **Whole KindBudget migration first** — rejected: too broad for a solo developer, mixes exact ledger data with AI, Firebase, planning, notifications and gamification, and would hide the riskiest decisions inside a large rewrite.
2. **Intelligence first** — rejected for first slice: strategically important but much harder because Nova's plaintext sync/action architecture must be replaced and ADR-0047 authority infrastructure is not yet proven.
3. **Backend/sync-first Économie** — rejected: pairing, exact-operation admission, conflict evidence and object-storage capability boundaries are not yet concrete enough; building them now would likely copy `dosync/1` prematurely.
4. **UI-first prototype** — rejected: a thin client without the Rust domain core would recreate the transitional fragmentation this migration is meant to end.
5. **No KindBudget import in slice one** — possible fallback if backup/import complexity grows, but not recommended because copy-only import is the safest evidence that migration semantics are real rather than aspirational. If descoped, the core ledger remains the slice and import becomes Batch 4b.

## 12. Main implementation risks

- **Schema overreach:** trying to model every KindBudget collection at once would defeat the slice. Mitigation: fail clearly on unsupported import collections and keep later features out of the schema until their slices exist.
- **Hidden floating-point money:** UI or AI boundaries can reintroduce numeric money. Mitigation: core parsing/property tests plus a source scan for forbidden money arithmetic.
- **Backup false confidence:** a backup that cannot restore under interruption is worse than no claim. Mitigation: restore drills, corrupted-input vectors and injected-failure rollback tests before the feature is called complete.
- **Browser overclaim:** same-code compilation does not prove durable encrypted browser storage. Mitigation: explicit capability matrix and no browser persistence claim until evidence exists.
- **Reactive architecture drift:** adding product methods directly to monolithic compatibility surfaces would weaken per-product isolation. Mitigation: product-feature shards and generated-surface checks before merge.
- **Partial product registration:** registering Économie in hardcoded guards before its app/browser/native scaffolding exists would create either false failures or pressure to weaken checks. Mitigation: registration and scaffolding land atomically, or the product stays explicitly unregistered until Batch 3.

## 13. Open decisions requiring explicit approval

These should be resolved before or during Batch 1, not silently chosen by implementation convenience:

1. **Internal code name:** recommend `economie` everywhere code identifiers are needed, with displayed product name `Dutiva Économie`.
2. **Currency model:** recommend explicit currency per account/transaction with CAD-only slice-one storage unless a bounded currency-exponent design is approved; legacy imports require member-confirmed CAD attribution.
3. **Amount ceiling:** recommend preserving KindBudget's conservative ordinary transaction-entry ceiling and preserving the higher transfer/card-payment source ceiling only for transfer/card-payment rows, so valid legacy payments are not rejected; account-balance bounds may differ but must be explicit.
4. **Category/account deletion:** recommend archive semantics instead of destructive deletion when history exists, and recommend refusing archive while active recurring rules still depend on the account/category until the member pauses or reassigns them. Recommend excluding archived items from new-entry pickers while preserving them in history/backup; exact current-summary presentation still needs approval.
5. **Backup cryptography/import breadth:** recommend compatibility-oriented passphrase envelope plus distinct Économie format, and recommend supporting both KindBudget backup formats unless implementation evidence shows the signed-in record format must be deferred behind an exact unsupported-format message.
6. **Native UniFFI surface:** recommend deferring unless a watch/native companion is actually in slice one; Flutter/frb is required.
7. **Browser persistence claims:** recommend implementing same-code browser support but making no durability/security claim until automated browser evidence exists.
8. **App lock/passkey hardening:** recommend explicitly deferring from slice one unless the founder wants it in the first usable build; at-rest encryption and backup recovery do not depend on it.
9. **Readable data export:** recommend treating encrypted backup/restore as recovery evidence for slice one and deciding separately whether release requires a human-readable export format; do not silently claim full data portability.
10. **Arithmetic amount entry:** recommend deferring expression parsing and split/tax/tip helpers unless the founder explicitly wants that feature in the first slice; if promoted, fractional-cent expression results need an explicit member-visible rounding/refusal policy rather than silent exactness claims.
11. **Recurring occurrence semantics:** recommend storing due occurrences as civil dates, using the schedule due date as the transaction occurrence and explicit one-at-a-time manual catch-up, rather than copying epoch/noon workarounds, auto-log runtime timestamps or silent bulk catch-up.
12. **Refund/overspend budget display:** recommend exact signed net arithmetic internally, with presentation flooring, net-credit and overspend copy decided explicitly rather than hidden clamping; do not let positive-room aggregation erase per-category facts.
13. **Debt-linked legacy transactions:** recommend preserving linkage only as inert provenance when rows are otherwise supported, or counting them unsupported if implementation review cannot make that boundary exact.
14. **Reconciliation adjustments:** recommend slice one reconcile the exact balance/cutoff only at first, with any budget-affecting adjustment entered explicitly by the member, unless a safer reviewed adjustment flow is designed.
15. **Budget-limit transfers:** recommend deferring the bucket-to-bucket limit transfer unless it can be implemented as one small atomic core operation with tests; it is useful but not essential to proving the ledger foundation.
16. **Native backup limits:** recommend choosing explicit size/row limits only after measuring representative export plaintext; do not silently inherit KindBudget's compatibility caps as the long-term product limit.
17. **Future-dated entries:** recommend rejecting new future-dated ordinary transactions in slice one unless a pending/planned-entry model is designed; do not accidentally copy KindBudget's immediate-balance-effect divergence.
18. **Mood tags:** recommend preserving exact expense-scoped mood data but deferring active mood UX unless it can remain a small optional input; do not copy silent type-dependent normalization.
19. **Category labels:** recommend treating category id as authority when it resolves; denormalized legacy labels are fallback/provenance, not a second source of truth, and rename behavior must be explicit for history and recurring review.
20. **Multiple backup owners:** recommend warning on every import that the vault is one member's ledger and requiring explicit confirmation when owner mismatch can be detected locally; do not persist raw legacy owner identifiers or treat them as authorization.
21. **Transaction dates:** recommend storing member-intended civil dates alongside exact instants so travel/timezone changes do not rewrite budget-month membership; legacy epoch-to-date conversion remains best-effort because KindBudget backups lack original timezone metadata.
22. **Date-only reconciliation ordering:** recommend surfacing or refusing ambiguous same-day date-only entries around reconciliation rather than silently trusting a synthetic noon instant; the exact UX needs approval.
23. **Ambiguous legacy categories:** recommend mapping missing/unresolved categories only through preview-counted repair to a clearly labeled uncategorized/General bucket while preserving the original label; never infer one side of a duplicate-name ambiguity silently.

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
3. manage recurring rules without duplicate logging;
4. export an encrypted backup and restore it correctly;
5. import the supported KindBudget subset with exact counts and no source mutation;
6. use the interface in English or French, light or dark, narrow or wide layouts;
7. understand that the product is local-only and which data is not yet migrated;
8. do all of the above without Firebase/Supabase/managed-backend expansion, floating-point money, merged product data or unverified claims.
