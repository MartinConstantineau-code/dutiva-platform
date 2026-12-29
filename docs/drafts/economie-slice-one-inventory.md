# Économie slice-one implementation inventory

**Status:** draft research input, 2026-12-28; not implementation authorization  
**Next review:** before Batch 1 of the Économie slice-one plan  
**Parent plan:** [Économie slice one](economie-slice-one.md)  
**Audit input:** [transitional-app audit](transitional-apps-audit.md)

This inventory makes the slice-one plan executable without turning the plan into implementation approval. It maps the exact KindBudget behavior worth porting, identifies import edge cases, and records the platform integration constraints found in the current repository.

## 1. Exact source collections in scope

Slice one supports only these KindBudget local-backup collections:

| KindBudget collection | Source model/codec | Économie treatment |
|---|---|---|
| `cashAccounts` | `CashAccount`, `encodeCashAccount`/`decodeCashAccount` | Import and implement |
| `budgets` | `BudgetCategory`, `encodeBudget`/`decodeBudget` | Import and implement as categories |
| `transactions` | `SpendTransaction`, `encodeTransaction`/`decodeTransaction` | Import and implement, with unsupported linkage preserved only as inert provenance where safe |
| `recurringRules` | `RecurringRule`, `encodeRecurringRule`/`decodeRecurringRule` | Import and implement manual schedules; do not activate auto-logging |

Every other collection is unsupported in slice one, including `profile`, `savingsGoals`, `debts`, `impulseItems`, `reminders`, `coachMessages`, `paydayPlans`, `plannedEvents` and `registeredFinance`. Unsupported collections must be counted and surfaced. They must not be silently dropped, guessed or partially converted.

## 2. Field-mapping decisions

### 2.1 Common fields

- Preserve source record identity through deterministic import ids, preferably a UUIDv5 or equivalent stable id derived from collection plus source document id. Do not use random ids for import: repeat imports must be idempotent.
- Drop the KindBudget `userId` owner value as an authorization/identity fact. The imported rows belong to the new local Économie owner. The source owner may be recorded only in an import receipt, not as a joinable cross-product identifier.
- Preserve valid `createdAtMillis`/`updatedAtMillis`; invalid or missing timestamps may fall back to import time only when the import receipt records that repair.
- Do not silently truncate overlong titles, notes, names or categories during import. Refuse or quarantine malformed rows with stable counts/codes.
- Preserve exact minor units. Never pass legacy numeric values through binary floating-point arithmetic.

### 2.2 Cash accounts

Source fields:

- `id`, `userId`, `name`;
- `accountType`: `CHEQUING`, `CREDIT_CARD`, `SAVINGS`, `CASH`;
- signed `balanceCents`;
- nonnegative `creditLimitCents`;
- `defaultAccount`;
- `lastReconciledAtMillis`;
- created/updated timestamps.

Mapping recommendations:

1. Preserve the account type exactly. Do not copy KindBudget's fallback-to-chequing parse behavior during import; unknown types are malformed input.
2. Add explicit ISO currency in Économie. Ask the member during import; CAD may be the default selection, never a silent assumption.
3. Preserve signed balance exactly. Credit-card positive balance means amount owed; negative balance means issuer credit.
4. Preserve reconciliation timestamp exactly because edit/delete correctness depends on it.
5. Validate balance and credit-limit bounds before any write.
6. If multiple imported accounts claim `defaultAccount`, keep at most one default using deterministic order and report the repair.

### 2.3 Budget categories

Source fields:

- `id`, `userId`, `name`, `iconKey`, `colorKey`;
- nonnegative `monthlyLimitCents`;
- created/updated timestamps.

Mapping recommendations:

1. Treat these as Économie budget categories.
2. Preserve monthly limit exactly.
3. Preserve icon/color keys as presentation metadata where the new design system has equivalents; otherwise map to a neutral token and count the repair.
4. Use archive semantics in the target rather than destructive deletion when transaction history exists.
5. Provide a built-in or first-run `General` category for blank/uncategorized transactions. If source rows reference a missing category, map only after explicit import policy records the fallback; never invent transaction amounts.

### 2.4 Transactions

Source fields:

- `id`, `userId`, `title`, positive `amountCents`;
- `categoryId`, `categoryName`, `moodTag`, optional `note`, `occurredAtMillis`;
- `entryType`: `EXPENSE`, `REFUND`, `INCOME`, `TRANSFER`;
- tax flags/category: `isPreTaxIncome`, `isTaxDeductible`, `taxCategory`;
- account linkage: `accountId`, nullable signed `accountBalanceDeltaCents`, `transferToAccountId`;
- debt linkage: `linkedDebtId`, `debtBalanceReductionCents`;
- created/updated timestamps.

Mapping recommendations:

1. Implement the four entry types exactly.
2. Budget-impact rule to port: expenses add to spending totals, refunds subtract, income and transfers do not affect spending totals.
3. Account-effect rule to port: for asset accounts, expense/transfer decrease balance and refund/income increase it; for credit-card liabilities, expense increases amount owed while refund/income/transfer decrease it.
4. Preserve the signed `accountBalanceDeltaCents` when present. It is exact evidence needed for safe edit/delete.
5. Refuse rows whose referenced account or transfer target is absent rather than silently breaking account linkage.
6. A transfer must link two distinct valid accounts. Do not represent it as two independent guessed rows.
7. Preserve `moodTag` only when it is one of the known values. Unknown values should be refused or quarantined, not silently coerced to `PLANNED`.
8. Preserve tax fields as inert provenance even though the tax feature is out of scope. They are user-entered data and may be needed by a later tax slice; they must not affect slice-one calculations.
9. Preserve debt linkage only as inert provenance if the row is otherwise supported. It must not affect balances or imply debt functionality exists. If this proves too ambiguous in implementation review, the safer alternative is to count debt-linked transactions as unsupported rather than partially importing them.
10. Validate type-dependent flags: pre-tax is meaningful only for income; tax-deductible/category is meaningful only for expenses. Malformed combinations should be quarantined or reported, not silently normalized.
11. Keep currency explicit and consistent with the linked account unless a multi-currency transfer design explicitly says otherwise. Slice one should not implement exchange-rate conversion.

### 2.5 Recurring rules

Source fields:

- `id`, `userId`, `title`, positive `amountCents`;
- `entryType`, `categoryId`, `categoryName`, `accountId`;
- `cadence`: `WEEKLY`, `BIWEEKLY`, `SEMIMONTHLY`, `MONTHLY`;
- `nextDueAtMillis`, `autoLogEnabled`, `active`, `lastLoggedPeriodKey`, `anchorDayOfMonth`;
- created/updated timestamps.

Mapping recommendations:

1. Implement manual due review/logging only in slice one.
2. Import `autoLogEnabled` as disabled in behavior. Preserve the original flag only in import evidence or inert provenance. An imported schedule must not appear to support automation that slice one does not have.
3. Preserve `active`, `lastLoggedPeriodKey` and `anchorDayOfMonth` exactly where valid; they prevent duplicate logging.
4. Port cadence advancement rules:
   - weekly: plus 7 days;
   - biweekly: plus 14 days;
   - semi-monthly: 1st/15th logic;
   - monthly: preserve anchor day across short months;
   - use local-noon or calendar-date logic to avoid DST drift.
5. Preserve compare-check behavior: logging an occurrence requires the expected current schedule state and exact period key; a changed schedule or already-logged period fails atomically.
6. Validate account/category references or report the repair path explicitly.

## 3. Behavioral test corpus to port

Highest-value KindBudget tests and what slice one should preserve from them:

| Source test evidence | Slice-one meaning |
|---|---|
| `transaction lifecycle rejects fractional cents and preserves exact amounts` | fractional legacy/input values fail closed; exact amounts survive round trips |
| `transaction add update and delete preserve exact cash account balance` | create/edit/delete account effects are exact and atomic |
| `editing or deleting a pre-reconciliation entry preserves the reconciled balance` | reconciliation cutoff is authoritative; missing effects are never guessed |
| `backdating a new entry before reconciliation does not change the reconciled balance` | occurrence time controls whether an account effect exists |
| `recurring transaction marks exact schedule once and repeat period fails atomically` | duplicate recurring logging is impossible even across retries |
| `budget transfer preserves exact cents and failed transfer is atomic` | budget/category adjustments cannot partially commit |
| `card payment updates both accounts atomically and reverse restores exact cents` | generalized transfer behavior must update both sides atomically |
| `failed mixed transaction rolls back documents and outbox rows` | injected SQLite failure leaves no partial domain or receipt state |
| `fractional legacy cents fail closed instead of rounding during migration` | backup/import migration never rounds fractional cents |
| `encrypted v1 backup migrates exact decimal money to payload v2` | legacy numeric input requires exact decimal-text parsing |
| `wrong passphrase and tampering are rejected` | backup cryptography/authentication evidence |
| `conflicting restore is refused atomically before any document is written` | restore preflight and transactionality |
| `legacy exact cent payload migration preserves unknown fields and base hashes` | forward-compatible unknown fields are not evidence of corruption by themselves, but financial canonical fields must be exact |
| `advanceNextDueMillis supports weekly/biweekly/semi-monthly/monthly edge dates` | calendar recurrence vectors include month-end and DST cases |
| `localDayDifference counts calendar days across DST` | date arithmetic is calendar-aware, not fixed 24-hour arithmetic |

The target need not port unrelated tests for debts, savings goals, coach actions, impulse pauses or reminders in slice one. Those tests remain important for later slices.

## 4. Backup/import compatibility constraints

KindBudget's local backup envelope is `KINDBUDGET-LOCAL-BACKUP-1` with PBKDF2-HMAC-SHA256 (600,000 iterations) and AES-256-GCM, a 16-byte salt, 12-byte IV, 16-byte authentication tag, passphrase length 12–256 chars and bounded file size. The encrypted payload is versioned JSON.

Implementation constraints:

1. If compatibility is chosen, implement the envelope exactly and test known vectors generated from the transitional implementation.
2. Do not confuse the legacy magic with a native Économie backup magic. The importer and exporter are separate format paths even if they share cryptographic machinery.
3. Legacy JSON numeric values must be parsed as decimal text or arbitrary-precision JSON numbers. Parsing them through binary floating point and then converting can violate the exact-money rule.
4. Legacy `payloadVersion` 1 money fields may be decimal major units; payload v2 uses exact cents. Mixed exact/legacy conflicts must fail closed.
5. Fractional cents are invalid, never rounded.
6. Unknown nonfinancial fields may be preserved or ignored only according to explicit format policy; unknown financial semantics are not importable.
7. Tombstones in local backups are part of the source snapshot. Slice one should not import tombstones as live records; it may count them in evidence. Restoring deletion lineage is not meaningful without sync.
8. `local_mutations` are explicitly derived on restore in KindBudget's own format. Économie slice one has no sync outbox to reconstruct, so mutation lineage must not be represented as sync evidence.

## 5. Platform integration constraints discovered

These are current repository facts that Batch 1/2 must handle.

### 5.1 Core construction

- `Core::open` requires a `Remote` implementation even when a product is local-only.
- The existing `offline::Offline` backend exists but is currently compiled only for tests, `preview` or `shelf` configurations. An accountless Économie feature must either compile a local/offline backend for `economie` or introduce a clearer local remote type.
- Product facades can hide sign-in/sync methods even if the generic `Core` has them. Économie should not expose them.
- Existing vault snapshot/restore support is generic and encrypted. It can support browser/device persistence, but it is not itself a member-facing backup format.

### 5.2 Store/schema

- `Store` uses one SQLCipher database and a global migration chain.
- `0082_shelf_backup.sql` is the latest migration at the time of writing; Économie's first migration is expected to be `0083_*`, subject to rebase.
- Product features compile against the same store schema even though modules are feature-gated. Schema naming must remain product-prefixed to preserve isolation and review clarity.
- Existing `ledger.rs` is Invest/server-ledger oriented. It must not be reused as Économie's budgeting ledger merely because both involve money.

### 5.3 Product surface and build guards

Adding a product is broader than adding one Rust module. The repository has hardcoded product lists and generated-surface checks in at least:

- `core/dutiva-core/Cargo.toml` feature composition;
- `packages/dutiva_bridge/rust/Cargo.toml` and bridge generated modules;
- `bindings/uniffi/Cargo.toml` if native bindings are included;
- `tool/check_product_features.sh`;
- `tool/check_product_surface.py`;
- `tool/check_native_product_flags.py` including its hardcoded product-count output;
- `tool/check_cross_product_isolation.py` product/application/vault/service-worker expectations;
- root `pubspec.yaml` workspace membership;
- `tool/gen_<product>_bridge.sh` generation scripts;
- `.gitlab-ci.yml`, gate scoping and product-native build configuration.

This means Batch 3 cannot be only a few Dart screens. It either needs complete product scaffolding for the platforms the guards expect, or the product must remain unregistered from those guards until scaffolding exists. Registering it prematurely would make static isolation checks fail; leaving it permanently outside them would weaken the architecture.

### 5.4 Flutter/browser scaffolding

Current product apps are expected to have product-scoped Android application IDs, iOS bundle IDs where present, browser vault names, service-worker cache prefixes and web core adapters. Économie needs equivalents such as:

- Android application id `ca.dutiva.economie`;
- iOS bundle id consistent with existing product naming conventions;
- browser vault namespace exactly `economie`;
- service-worker cache prefix `dutiva-economie-`;
- product bridge import `package:dutiva_bridge/economie.dart`.

These names are recommendations for review, not final brand/deployment decisions.

### 5.5 Localization and design

- The bilingual catalogue pattern is one product file such as `packages/dutiva_l10n/lib/economie.dart`.
- User-visible copy must be `{en, fr}` from the start, with self-authored French marked according to repository rules.
- Money display must use shared formatting, not a bare currency symbol or ad hoc concatenation.
- KindBudget progress percentages sometimes use floating-point ratios for presentation. Slice one should prefer integer percent/per-mille calculations or clearly presentation-only ratios; money amounts themselves must never be floating point.

## 6. Implementation questions this inventory answers

1. **Should imports reuse source document ids?** No; use deterministic derived ids so repeat imports are idempotent without confusing source identity with native identity.
2. **Should blank/missing category references be accepted?** Only through explicit `General` fallback policy and receipt evidence, never silent normalization.
3. **Should auto-logging flags be preserved as active?** No. Slice one has no automation, so imported automation must be disabled and reported.
4. **Should debt-linked transactions be imported?** Only if linkage is preserved as inert provenance and does not affect behavior; otherwise count them unsupported. This remains a review decision.
5. **Should Invest's existing cash ledger be reused?** No. It encodes Invest/server authority semantics rather than Économie's local budgeting ledger semantics.
6. **Can slice one avoid registering product guards?** Not permanently. A core-native product must eventually satisfy the same product isolation/feature-surface guards as other products.

## 7. Remaining implementation unknowns

These still need Batch 1 design review:

- exact Rust representation of minor units and decimal-boundary API;
- exact backup cryptography crate choice and zeroization expectations;
- whether native UniFFI scaffolding is required now or explicitly deferred;
- whether browser persistence is part of the first executable milestone or a follow-on validation milestone;
- exact product copy for unsupported-import collections in English and French;
- whether debt-linked transactions are inert-provenance imports or unsupported rows.
