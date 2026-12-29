# Économie slice-one implementation inventory

**Status:** accepted implementation inventory companion, amended through Batch 1 founder design review, 2026-12-29
**Next review:** during Batch 1 implementation review and before any production migration/cutover
**Parent plan:** [Économie slice one](economie-slice-one.md)
**Audit input:** [transitional-app audit](../drafts/transitional-apps-audit.md)

This inventory makes the approved slice-one plan executable. Batch 1 founder design review has resolved the major storage, ledger, automation, recurrence, transfer, reconciliation, identity and timezone boundaries; implementation-level details remain explicit near the end. It maps the exact KindBudget behavior worth porting, identifies import edge cases, and records the platform integration constraints found in the current repository.

## 1. Exact source collections in scope

Slice one supports only these KindBudget collections across the backup formats in scope:

| KindBudget collection | Source model/codec | Économie treatment |
|---|---|---|
| `cashAccounts` | `CashAccount`, `encodeCashAccount`/`decodeCashAccount` | Import and implement |
| `budgets` | `BudgetCategory`, `encodeBudget`/`decodeBudget` | Import and implement as categories |
| `transactions` | `SpendTransaction`, `encodeTransaction`/`decodeTransaction` | Import and implement, with unsupported linkage preserved only as inert provenance where safe |
| `recurringRules` | `RecurringRule`, `encodeRecurringRule`/`decodeRecurringRule` | Import and implement automation-first schedules; exact valid rules default automation-on |

Every other collection is unsupported in slice one, including `profile`, `savingsGoals`, `debts`, `impulseItems`, `reminders`, `coachMessages`, `paydayPlans`, `plannedEvents` and `registeredFinance`. Unsupported collections must be counted and surfaced. They must not be silently dropped, guessed or partially converted. Local-document backups additionally declare external attachments excluded; receipt/media bytes are therefore not part of either migration artifact and must never be implied as migrated.

## 2. Field-mapping decisions

### 2.1 Common fields

- Preserve source record identity through deterministic import ids, through a UUIDv5 or equivalent stable id derived from collection plus logical source row id. Do not use random ids for import: repeat imports and backup-restored vault copies must remain idempotent.
- Repeat-import semantics are merge-only: an identical existing imported row is skipped, the same key with different normalized financial content is a conflict/refusal rather than an overwrite, and rows absent from a later backup are never deleted. Conflict comparison must exclude import provenance/receipt metadata and legacy sync revision metadata: the same logical row appearing in both legacy backup formats must not become a false conflict merely because `legacy_source` or revision lineage differs. Created/updated timestamps are preserved as evidence but a timestamp-only difference should not be the sole financial conflict. Provenance should preserve first sighting or append-only source sightings without overwriting row truth. This assumes source row ids are stable across the two formats for the same logical row; that is a plausible sync-model inference, not an evidenced guarantee, so it is explicitly listed as an unknown rather than treated as proven compatibility. Legacy import is not synchronization.
- Duplicate source collection/id keys inside one backup are malformed input. They must be counted/refused before import; never let a later row overwrite an earlier row while parsing.
- Drop the KindBudget `userId` owner value as an authorization/identity fact. The imported rows belong to the new local Économie owner. Do not persist raw owner identifiers as joinable provenance. A slice-one vault is one member's ledger, so multiple owner identifiers inside one backup or a different identifier across repeated backups must produce one explicit warning/confirmation before apply rather than silently merging two people's finances. To compare across imports without storing raw identities, use a vault-local keyed pseudonym inside the encrypted vault solely for same-vault comparison; it must never sync, telemetry-report or join across products. Missing/blank owner values are counted as unknown rather than treated as proof of same ownership.
- Preserve valid `createdAtMillis`/`updatedAtMillis`. Zero is not treated as a real creation/update time for this app era; invalid, missing, zero or misordered timestamps may fall back to import time only when the import receipt records that repair, otherwise the row is ineligible.
- Do not silently truncate overlong titles, notes, names or categories during import. Refuse or quarantine malformed rows with stable counts/codes. Optional legacy strings that are blank or whitespace-only (notes, tax categories, denormalized labels) normalize to null only as counted representation repairs; required names/titles that are blank remain malformed rather than being filled in.
- Import is historical insertion, never balance replay. Source account balances are already current at backup time. Imported transactions must be inserted without applying their stored account effects again, while preserving exact deltas/cutoffs needed for later edit/delete behavior.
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

1. Preserve the account type exactly. Do not copy KindBudget's fallback-to-chequing parse behavior during import; unknown types are malformed input. In the target, account type and currency should be immutable after creation because changing either invalidates the meaning of historical signed deltas; name, credit limit and archive state are the editable account fields. Balance changes only through exact transaction effects or reconciliation, never free-form editing. Active default-account selection is promoted, but as explicit target-owned device-local convenience state rather than a mutation of financial truth.
2. Add explicit currency in Économie. Founder direction is a multi-currency-safe schema/API with CAD-only slice-one admission: persist an explicit three-letter currency code rather than hardcoding CAD in storage constraints, while the first domain implementation accepts only CAD because KindBudget does not carry currency and currency-exponent/conversion behavior is not yet implemented. Ask the member to confirm that imported legacy amounts are CAD; never silently assume it. Multi-currency activation requires a later explicit currency-registry, exponent, budget-presentation and conversion-transfer design.
3. Preserve signed balance exactly. Credit-card positive balance means amount owed; negative balance means issuer credit. Negative chequing/savings/cash balances are also valid ledger states in this manual product: they may represent overdrafts or uncorrected member error, so Économie must not reuse Invest-style overdraft refusal semantics. Present them calmly as reconciliation-needed facts rather than failures.
4. Preserve reconciliation timestamp exactly because edit/delete correctness depends on it. In both KindBudget implementations, creating an account sets that timestamp to creation time because the entered opening balance is already member-confirmed; target account creation should do the same rather than treating the opening balance as unreconciled. The comparison is strict: only entries occurring after the cutoff have balance effects; an entry exactly at the cutoff is treated as already reconciled. A remaining precision problem is intrinsic to date-only entry: KindBudget synthesizes local noon for custom dates, so a same-day custom entry can be ordered before/after reconciliation incorrectly if the real-world event time is unknown. Économie carries occurrence precision through the civil-date/optional-instant model and must surface or refuse same-day reconciliation ambiguity deliberately rather than trusting synthetic ordering.
5. Validate balance and credit-limit bounds before and after any write. KindBudget validates input balances but does not clearly enforce the account bound after applying every transaction delta; Économie must use checked arithmetic and fail the whole SQLite transaction if either side of a transaction/transfer would leave an account outside explicit bounds. Credit limit is meaningful only for credit-card accounts: zero should mean none/unknown, non-card accounts should carry zero, and legacy nonzero non-card limits are type-inconsistent input to quarantine or repair explicitly. It is member-maintained credit-limit metadata, not issuer authorization truth or a hard transaction cap: a manually maintained liability may exceed it and should be surfaced as reconciliation-needed information rather than refused. KindBudget also silently truncates new account names to 60 characters; Économie should bound input/UI explicitly and refuse or quarantine overlong legacy rows rather than copying silent truncation.
6. Treat imported `defaultAccount` only as a weak hint, not authoritative member preference. In KindBudget the durable default used by the UI is an Android-local preference absent from backups; the account field is written at creation but is not maintained when the preference changes. Do not repair multiple flags as if they were exact financial facts.
7. Recommended archive dependency rule: refuse to archive an account while active recurring rules still reference it. The member should pause or reassign those rules first; silently pausing, detaching or deleting them would hide a financial behavior change.

### 2.3 Reconciliation adjustment semantics

KindBudget's reconciliation primitive does two things atomically: it sets the account balance to the member-confirmed actual balance and advances `lastReconciledAtMillis` to now. It returns the signed difference between actual and prior balance. The UI may optionally log a separate “balance check-in” transaction after reconciliation; because reconciliation has already corrected the account, that transaction deliberately has no account linkage/effect and exists only to affect budget/history.

Do not copy the adjustment-entry semantics blindly:

- an adjustment entry is not an account effect and must not receive a guessed `accountBalanceDeltaCents`;
- for asset accounts, a negative adjustment generally represents unrecorded spending while a positive adjustment generally represents unrecorded income;
- for liabilities, increased amount owed generally represents unrecorded spending, but decreased amount owed may be a payment, refund or correction and must not automatically be represented as income;
- approved target behavior is an explicit member-reviewed adjustment flow. Reconciliation first returns the signed difference/cutoff. The member may then enter missing backdated transactions — which affect budget/history but, being before the cutoff, do not affect the already-reconciled balance — or create an explicit reconciliation-adjustment entry with member-chosen entry type/category and structured reconciliation provenance. Adjustment entries are accountless for balance purposes, never receive `accountBalanceDeltaCents` and must be visibly described as reconciliation corrections rather than bank transactions. Silent direction inference is not acceptable, especially for liabilities.

The reconciliation cutoff itself remains essential regardless of the adjustment UX decision.

A precision-aware target comparison needs more than one epoch integer:

- real occurred-at instants can compare directly with the cutoff instant;
- civil-date-only transactions can compare safely against the reconciliation civil date when the dates differ;
- same-civil-date ordering is ambiguous unless the member or exact evidence resolves it;
- native reconciliation should therefore store the member-intended reconciliation civil date alongside the exact cutoff instant, while legacy conversion of that civil date is import-time best-effort evidence rather than exact recovery. Because KindBudget did not store the timezone or civil date, deriving `last_reconciled_on` from the legacy instant must use the explicit import timezone and be counted/shown as an inference; near-midnight legacy cutoffs remain inherently uncertain;
- traveling after reconciliation must not silently rewrite either the stored transaction civil date or the stored reconciliation civil date.

### 2.4 Budget categories

Source fields:

- `id`, `userId`, `name`, `iconKey`, `colorKey`;
- nonnegative `monthlyLimitCents`;
- created/updated timestamps.

Mapping recommendations:

1. Treat these as Économie budget categories.
2. Preserve monthly limit exactly as source evidence, but do not treat it as effective for all historical months: KindBudget stores only the mutable current scalar. Import the value as an effective-dated allocation beginning in the backup snapshot month, count/show that inference and leave earlier months without reconstructed budget-limit truth.
3. Preserve icon/color keys verbatim as presentation metadata. The target design system should render unknown legacy keys through a neutral token fallback without rewriting the stored value; replacing them during import would lose source evidence. New target writes must use valid design-system keys.
4. Use archive semantics in the target rather than destructive deletion when transaction history exists.
5. Treat budget categories as spending buckets, not as required labels for every transaction type. Income and transfer rows may carry a source label, but they do not need a spending-bucket reference.
6. Provide a built-in uncategorized/`General` spending category for blank/uncategorized expense/refund transactions. It must be a stable semantic built-in whose display name comes from bilingual catalogue strings, not an English word hardcoded as localization truth; user-created category names remain member-entered free text. Legacy `general`/`General` is usually this virtual fallback rather than proof that a user-created category row exists. If source rows reference a missing spending category, apply only the approved automation-balanced repair policy: exact unique-name repair automatically, blank expense/refund fallback to uncategorized, duplicate/no-match fallback to uncategorized with original label preserved and counted; never invent transaction amounts or silently choose one duplicate.
7. New KindBudget category writes require positive monthly limits up to 100,000,000 cents and names up to 40 characters. Local-backup validation admits nonnegative limits up to 1,000,000,000 cents, while signed-backup validation has only a nonnegative integral check and no collection-specific upper ceiling. Import must not treat either format validation as target admission; zero/oversized legacy rows need explicit admission, counted repair or quarantine rather than silent tightening. New target writes need an explicit stricter bound. KindBudget starter categories are localized once from the device locale and then stored as ordinary free-text budget rows; they do not continue localizing when the member changes language. If Économie offers starters, it must decide whether they are semantic built-ins or one-time localized user rows, and seeding must be idempotent rather than duplicating templates.
8. New Économie writes should use exact category ids and should refuse duplicate case-insensitive names among active user categories to avoid ambiguous member choice; imported duplicate legacy categories may coexist as exact-id rows rather than being merged. Rename/reactivation operations must not silently recreate ambiguity.
9. KindBudget has an atomic “transfer budget between buckets” operation that moves monthly limit from one category to another while leaving at least one cent in the source. This is a budget-allocation adjustment, not an account/money transfer. The feature is promoted into slice one as a core-owned idempotent operation over effective-dated allocations: the member chooses the effective month, the core resolves both allocations in effect for that month, requires explicit non-null source and destination limits, moves positive exact minor units without exceeding the source allocation, writes replacement allocations effective that month forward, and commits atomically. Full transfer down to explicit zero is allowed because zero is meaningful; KindBudget’s one-cent residue is arbitrary parity. Transfers into a null/no-limit category are refused unless a separate member-confirmed “make this an envelope” flow first sets an explicit allocation. Copy must say the change applies forward; a one-month-only adjustment requires an explicit later reversion allocation.
10. KindBudget destructively deletes categories even when history references them. The target archive behavior is an intentional improvement, not source parity. Recommended dependency rule: refuse to archive a category while active expense/refund recurring rules still reference it; historical transactions remain valid either way. If pausing a rule is allowed as the escape hatch, reactivating it while the dependency remains archived must also refuse rather than resurrecting writes into an archived account/category. Archive semantics still need exact presentation rules: archived categories/accounts should be unavailable for new entries by default, while historical rows and backups must remain intact; whether current-month/account summaries include or separately disclose archived balances is a deliberate product decision, not an implementation detail.

### 2.5 Transactions

Source fields:

- `id`, `userId`, `title`, `amountCents` normally positive through write paths, but potentially zero or above target ceilings in signed-backup validation;
- `categoryId`, `categoryName`, `moodTag`, optional `note`, `occurredAtMillis`;
- `entryType`: `EXPENSE`, `REFUND`, `INCOME`, `TRANSFER`; target admission remains positive exact minor units: format-valid zero legacy rows must be counted/quarantined rather than coerced.
- tax flags/category: `isPreTaxIncome`, `isTaxDeductible`, `taxCategory`;
- account linkage: `accountId`, nullable signed `accountBalanceDeltaCents`, `transferToAccountId`;
- debt linkage: `linkedDebtId`, `debtBalanceReductionCents`, where an explicit reduction must fit within the transaction amount and a missing reduction historically means the full payment in debt-helper semantics;
- created/updated timestamps.

Mapping recommendations:

1. Implement the four entry types exactly. Do not copy KindBudget’s fallback enum parsing for `entryType`, `cadence`, `accountType` or other semantic enums during import: unknown values are malformed input, not silently coerced rows.
2. Budget-impact rule to port: expenses add to spending totals, refunds subtract, income and transfers do not affect spending totals. KindBudget substitutes “now” when a transaction input epoch is missing/nonpositive; Économie must not copy that hidden fabrication. Native entry requires an explicit civil date. Missing, zero or nonpositive legacy occurrence timestamps cannot yield the member-intended civil date, so those rows are ineligible unless the member explicitly supplies a dated repair; import time must never be substituted as financial history.
3. Category references should be required for new expense/refund entries but nullable for income/transfer entries. Legacy income/transfer category names can be preserved as display/provenance text without fabricating `Income` or `Transfer` spending buckets. In particular, KindBudget income entries commonly use sentinel `categoryId = "income"`/`categoryName = "Income"`, and card payments use `categoryId = "transfer"`/`categoryName = "Transfer"`; those sentinels are not budget-category foreign keys and must be normalized to no category reference while preserving labels as provenance and counting the repair. Recommended target improvement: store the member-intended civil transaction date (`YYYY-MM-DD`) as the display/month authority. Keep an occurred-at instant only when one is actually known or when preserving legacy ordering evidence; do not fabricate exact time for a date-only entry. KindBudget stores only an instant and often synthesizes local noon for custom dates, so traveling or changing device timezone can move an entry across a display/month boundary even though the member's intended date did not change. Import derivation of `occurred_on` therefore uses the explicit import timezone and must be counted/shown as legacy inference: the original timezone was not stored, and even synthetic local-noon rows can cross a date under large timezone differences. When both `categoryId` and `categoryName` exist, the id must be authoritative whenever it resolves: a category rename should change current display through that reference rather than rewriting ledger history, while the stored transaction label remains fallback/provenance for missing or imported rows. Recurring compare-checks likewise must not treat a stale denormalized label as authority when the id is exact.
4. Account-effect rule to port for ordinary non-transfer entries: for asset accounts, expense decreases balance and refund/income increase it; for credit-card liabilities, expense increases amount owed while refund/income decrease it. KindBudget applies that effect immediately even when `occurredAtMillis` is future-dated, while monthly budget totals exclude future rows until they occur. That divergence must be an explicit Économie decision rather than accidental parity.
5. KindBudget's `TRANSFER` is narrower and stranger than a general double-entry transfer. A linked card payment has `accountId` plus `transferToAccountId` and updates both accounts atomically; an unlinked transfer has no destination and only its stored primary-account delta is exact evidence. Do not treat every legacy transfer as a modern two-sided account transfer. A legacy row may be treated as a dedicated card payment only when the source account is liquid (`CHEQUING`/`CASH`), the destination is a credit card, the amount is within the dedicated payment ceiling and the stored primary delta is exactly `-amount`; otherwise the linkage is not reliable enough to normalize and the row must be quarantined or treated as one-sided legacy evidence according to the admission policy. The dedicated source path also requires the card to have a positive amount owed before payment, although an overpayment can still create a negative issuer credit because payment amount is not capped by the current balance. It writes hardcoded English title/note text and non-expense `PLANNED` mood; Économie must treat those as generated legacy provenance, normalize mood away and generate localized target copy rather than preserving English as member-entered truth.
6. Recommended target behavior: new member-created account-to-account transfers require two distinct valid accounts and update both atomically. The exact target delta matrix is: source asset account decreases and source liability increases (using credit), while destination asset account increases and destination liability decreases (paying down debt). In numeric minor-unit deltas where positive credit-card balance means amount owed, the matrix is asset→asset `-a/+a`, asset→liability `-a/-a`, liability→asset `+a/+a` and liability→liability `+a/-a`. The matching signs in two combinations are consequences of liability sign semantics, not evidence that one stored primary delta is universally sufficient. KindBudget's generic `transactionAccountBalanceDeltaCents` helper does not model that full matrix; it treats transfer like the narrow card-payment row, so do not reuse it as a general double-entry rule. Legacy unlinked transfers may be imported only as legacy one-sided transfer records using their stored exact delta; their amount/account/type should be immutable or heavily constrained unless an exact legacy-semantics edit path is implemented.
7. Preserve the signed `accountBalanceDeltaCents` when present. It is exact evidence needed for safe edit/delete. Its absence is also meaningful and must not be guessed. KindBudget's precise edit rule is narrower than “never establish”: an edit may establish a new post-cutoff effect only when the original entry already had exact delta evidence or was originally pre-cutoff; an originally post-cutoff entry with missing delta cannot gain a guessed effect merely because it was edited.
8. KindBudget's linked-payment edit/delete path refuses when either account is missing and refuses when the two accounts' reconciliation-cutoff behavior differs. Port that refusal discipline; do not partially reverse one side.
9. Account linkage and transfer destination are immutable in KindBudget's transaction-edit API. Slice one should keep them immutable unless a fully evidenced exact migration path exists; delete/reverse and recreate is safer than ambiguous relinking.
10. Do not port the dedicated `reverseCreditCardPayment` helper blindly: unlike the general transaction-delete path, it does not apply the reconciliation-cutoff check before reversing both balances. Target reversal must go through cutoff-aware exact transaction deletion or explicitly close that weakness.
11. Recommended missing-linkage policy: refuse/quarantine rows whose transfer target is absent or whose nonblank account reference does not resolve. Blank account linkage is valid accountless source behavior, not a repair: a legacy historical row with no account reference/delta imports as accountless exactly. Never silently strip linkage from a row whose stored delta implies account evidence.
12. Preserve `moodTag` only when it is one of the known values. Unknown values should be refused or quarantined, not silently coerced to `PLANNED`. Active mood UX is promoted: members may optionally select `planned`, `essential`, `treat` or `impulse` on expense entries, and display/filtering may use that exact tag. Économie must never infer mood from merchant, amount, category or model output; imported or generated non-expense `PLANNED` values are normalized away as counted legacy provenance.
13. Preserve tax fields exactly. Because human-readable tax-review export is promoted, slice one exposes them as optional member-entered metadata (`pre-tax income`, `flagged for tax review`, free/preset tax category within bounds), but they remain classification/export facts only. They must not trigger Canadian tax-engine behavior, tax advice, withholding decisions or automatic reserve calculations.
14. Preserve debt linkage only as inert provenance when the row is otherwise supported. It must not affect balances, budgets or debt functionality and copy must not imply debt tracking exists. The raw legacy fields may be retained because they are member-entered migration evidence, but the ambiguous “missing reduction means full payment” helper rule must not be reactivated; a future debt slice must re-review those semantics before using them.
15. Validate type-dependent flags: pre-tax is meaningful only for income; tax-deductible/category is meaningful only for expenses. Malformed combinations should be quarantined or reported, not silently normalized. This is stricter than KindBudget's write path, which silently clears irrelevant flags; new Économie domain input should reject them or the UI must make them impossible to submit. Mood is likewise meaningful only for expenses: KindBudget commonly writes `PLANNED` for non-expense generated/parser rows and its raw enum parser falls back to `PLANNED` for unknown values, so neither is proof of member intent. Économie should make mood impossible outside expenses and count explicit legacy normalization rather than pretending the default was member-entered truth.
16. Keep currency explicit and consistent with the linked account. Slice one admits CAD only and must not implement exchange-rate conversion; non-CAD legacy data is outside the slice-one importer rather than coerced. The schema/API should still avoid CAD-only structural assumptions so later multi-currency support does not require rewriting ledger identity or totals semantics.
17. Preserve type-dependent amount ceilings exactly or make an explicit stricter refusal policy: ordinary transaction entry is bounded to 100,000,000 cents, while the dedicated card-payment path accepts up to 1,000,000,000 cents. KindBudget's generic edit path applies the ordinary ceiling even to a linked payment, so a valid large legacy payment may be immutable in practice. Do not discover this distinction only after a valid legacy transfer fails import or edit review.

### 2.5.1 Promoted amount-entry helpers

KindBudget's quick-entry sheet already contains arithmetic input and one-tap amount helpers. These features are promoted, but their target semantics must be stricter than the Kotlin prototype:

1. Arithmetic input supports ordinary everyday expressions using `+`, `-`, `*`/`×`/`x` and `/`/`÷`, with multiplication/division precedence and without arbitrary eval, parentheses, variables or hidden locale rewriting. English and French member-number normalization must reuse the core money parsing path rather than a second adapter/UI parser.
2. Plain decimal input remains exact input: fractional cents are invalid, never rounded. Arithmetic/helper arithmetic is exact decimal or rational arithmetic internally, never binary floating point. If the final result is not representable exactly in the currency's minor units, the core must return a rounding-required result and the UI must show the exact unrounded consequence plus the proposed half-up minor-unit result for explicit member confirmation. Silent rounding is forbidden even though KindBudget currently rounds expression results half-up.
3. The promoted split/tax/tip helpers are amount-input conveniences equivalent to KindBudget's `÷2`, `+10%`, `+15% tip` and `+20%` chips. They replace/preview the amount currently being entered only after member confirmation. They do not create multiple transactions, split one transaction across categories, calculate jurisdiction-specific tax, or constitute tax advice.
4. Helper behavior is money arithmetic and therefore belongs behind the core facade even though it has no durable ledger effect. Flutter may render the preview, but must not reimplement scaling/evaluation rules.
5. Final accepted amounts still pass the ordinary entry/type-dependent ceiling and positivity checks. Helper use is input provenance at most; once confirmed, the stored ledger row is the exact confirmed amount, not the expression text.

### 2.6 Recurring rules

Source fields:

- `id`, `userId`, `title`, `amountCents` normally positive through write paths; signed-backup validation enforces positive amounts up to 100,000,000 cents, while local-backup validation admits zero up to 1,000,000,000 cents;
- `entryType`, `categoryId`, `categoryName`, `accountId`;
- `cadence`: `WEEKLY`, `BIWEEKLY`, `SEMIMONTHLY`, `MONTHLY`;
- `nextDueAtMillis`, `autoLogEnabled`, `active`, `lastLoggedPeriodKey`, `anchorDayOfMonth`;
- created/updated timestamps.

Mapping recommendations:

1. Implement automation-first due logging in slice one. Exact valid occurrences auto-commit chronologically, including catch-up occurrences after the app was closed; ambiguous/invalid occurrences become review items without blocking unrelated valid occurrences. Do not implement recurring transfers in slice one: KindBudget’s current UI exposes income/expense schedules, the signed-in backup validator permits expense/refund/income but excludes transfer, and a correct recurring two-sided transfer needs transfer-target modeling that is not yet designed.
2. Preserve the legacy `autoLogEnabled` flag only as import evidence/inert provenance. Because KindBudget defaults the flag to false, false is not reliable proof of deliberate opt-out; exact imported rules therefore default to automation-on in Économie with visible pause/disable control.
3. Preserve `active` and `lastLoggedPeriodKey` exactly where valid; they prevent duplicate logging. A concrete monthly `anchorDayOfMonth` must be preserved because it prevents short-month drift. A missing/zero monthly anchor is compatibility input, not malformed data: resolve it once from the initial next-due civil date, count/show that inference, and store a concrete 1–31 anchor so a February clamp does not permanently drift later months. Nonmonthly anchor values remain inert compatibility metadata and may stay zero.
4. KindBudget recurring income uses sentinel `categoryId = "income"`/`categoryName = "Income"` rather than a budget-category reference. Normalize that sentinel the same way as transaction income rows: no category reference, label preserved as provenance, repair counted. Blank legacy account linkage cannot become a fabricated account, but it is not automatically malformed: KindBudget explicitly allows a schedule with no selected account, meaning occurrences log without an account effect. Preserve blank linkage as null. A nonblank account reference that does not resolve is broken linkage and should make the schedule ineligible or require explicit member repair; blank category linkage may use the explicit uncategorized fallback only when that repair is counted.
5. Port cadence advancement rules as calendar-date rules, not epoch arithmetic:
   - weekly: plus 7 days;
   - biweekly: plus 14 days;
   - semi-monthly: before the 15th advances to the 15th; on/after the 15th advances to the 1st of the next month;
   - monthly: preserve anchor day across short months by clamping to that month's last day.
   Recommended target improvement: store the next due occurrence as a civil local date (`YYYY-MM-DD`) rather than a UTC epoch instant. KindBudget's local-noon timestamp is a workaround for date-only recurrence and remains vulnerable to member timezone changes; date arithmetic avoids DST drift entirely. Imported epoch values must be converted once using the explicit import/member timezone, with any non-noon/timezone-sensitive conversion counted in preview evidence. KindBudget backups do not carry the original timezone, so this conversion is necessarily best-effort for epochs near a date boundary or when the member imports in a different timezone; the preview must not present it as exact recovery of the original civil date.
   - KindBudget duplicate period keys are the occurrence's local `YYYY-MM-DD` civil date for every cadence. That rule is consistent but still depends on the device timezone in effect when the epoch due instant is interpreted. Économie should make the due civil date itself the stored period identity rather than reconverting an epoch through hidden ambient timezone state.
6. Preserve compare-check behavior: logging an occurrence requires the expected current schedule state and exact period key; a changed schedule or already-logged period fails atomically. The source compares active state, expected next-due instant, title, amount, entry type, category id/name and account linkage before writing. Économie should compare the full behavior-bearing schedule input, including cadence/anchor as applicable, rather than treating that source subset as sufficient. If Économie derives the next occurrence in the core, it must not copy the fallback that silently uses “now” when a next-due value is absent.
7. Validate account/category references or report the repair path explicitly. Target admission remains positive exact minor units: format-valid zero or oversized legacy recurring amounts must be counted/quarantined rather than coerced. A missing, zero or nonpositive legacy next-due instant cannot yield the next civil due date, so the schedule is ineligible unless the member explicitly supplies a dated repair; import time must never become the due date.
8. Editing a recurring rule changes future occurrences only. It must never retroactively rewrite already logged transactions; the compare-check exists precisely so a stale review cannot log under changed terms. KindBudget also writes a hardcoded English “Logged from recurring schedule” note and hardcoded `ESSENTIAL` mood into generated transactions; Économie must not copy either as member-entered truth. Generated occurrence provenance belongs in structured recurring linkage/provenance. Active manual mood selection is promoted, but generated recurring occurrences still do not invent a mood: automatic occurrences have no mood tag unless a later member edit explicitly chooses one.
9. KindBudget skip behavior only advances `nextDueAtMillis`; it records no durable skipped-occurrence outcome, so later audit cannot distinguish a deliberate skip from a missed occurrence and backup round-trip carries only the advanced schedule. Économie should implement explicit occurrence-outcome rows atomically with logging/skipping and due-date advancement; the same transaction must refuse an already-skipped or already-logged period rather than creating contradictory evidence. Legacy backups contain no evidence from which historical skips can be reconstructed.

## 3. Budget-calculation policy to port or improve

KindBudget currently computes monthly budget state in the Android view model. Économie must move this rule into the Rust core. The useful source behavior is:

- current monthly periods are local calendar months in the explicit member/device timezone, not fixed 30/31-day windows or UTC-month shortcuts. For native Économie rows, month membership should use the stored member-intended civil transaction date rather than reconverting an instant after travel;
- KindBudget's quick “yesterday” input subtracts 24 hours rather than resolving the previous civil date. Économie should not copy that shortcut; quick-date choices must be calendar-date operations in the explicit member timezone;
- current-month totals include transactions whose member-intended civil date falls from the month start through the current civil date; future civil dates do not affect current totals. This is whole-civil-date membership, so a legacy same-day future instant is not intraday-excluded the way KindBudget’s epoch comparison may exclude it;
- historical month queries, if implemented, should use the complete local-calendar month rather than cutting off at the current time of day;
- expenses contribute positively and refunds negatively; income and transfers do not affect budget use;
- category matching is primarily by exact category id. New target writes always carry exact ids. Approved balanced import repair: exact ids win; blank expense/refund categories map to the built-in uncategorized classification as counted repair; an unresolved nonblank category maps automatically when exactly one active category matches the preserved label under the documented case-insensitive comparison; duplicate matches or no match become the built-in uncategorized classification with the original label preserved as provenance and the repair counted. They are never silently attributed to one duplicate. Uncategorized `general` rows are not automatically a budget envelope merely because they carry that fallback label; Économie represents uncategorized spend distinctly from an explicit zero-limit bucket.

KindBudget stores one current `monthlyLimitCents` scalar per category, not month-specific or effective-dated budget allocations. Editing it therefore changes the room/overspend interpretation of historical months as well as the current month. Économie instead uses effective-dated allocations: each allocation row has a category, `YYYY-MM` effective month and either null/no-limit or an explicit nonnegative exact minor-unit limit. The allocation in effect for a month is the latest row whose effective month is on or before that month. This preserves historical interpretation when a limit changes, while still allowing explicit correction of an allocation row when the member is correcting recorded truth rather than changing policy. Imported legacy scalars seed only the backup snapshot month forward; they must not fabricate older effective history.

The target improves ambiguous presentation explicitly: keep exact signed net arithmetic internally and in core facts. A month with more refunds than expenses is a net credit and must be surfaced as such; presentation may floor a narrow “budget used” meter at zero only when separate copy exposes the net credit. Never let flooring corrupt stored, exported or aggregate arithmetic. Positive-room aggregation means unused room in one bucket does not cancel overspending in another. Économie omits KindBudget’s whole-month-plan cap because that depends on profile/monthly-income features outside the slice; it must not copy half of the formula accidentally. Per-bucket presentation must show exact overspending and distinguish null/no-limit classification from explicit zero allocation.

Account summary calculations must also be core-owned if shown. KindBudget's useful semantics are: chequing plus cash is liquid cash, savings is separate, credit-card “owed” sums positive card balances without letting a negative issuer credit on one card pay another card, payoff reserve is positive liquid cash capped at owed, shortfall is the uncovered remainder, and net spendable cash is signed liquid cash minus owed. This is deterministic presentation support, not advice or live institutional truth; copy must describe member-maintained ledger balances rather than bank/issuer balances. If slice one omits the summary, the UI must not reimplement it locally.

## 4. Behavioral test corpus to port

Highest-value KindBudget tests and what slice one should preserve from them:

| Source test evidence | Slice-one meaning |
|---|---|
| `transaction lifecycle rejects fractional cents and preserves exact amounts` | fractional legacy/input values fail closed; exact amounts survive round trips |
| `transaction add update and delete preserve exact cash account balance` | create/edit/delete account effects are exact and atomic |
| `editing or deleting a pre-reconciliation entry preserves the reconciled balance` | reconciliation cutoff is authoritative; missing effects are never guessed |
| `backdating a new entry before reconciliation does not change the reconciled balance` | occurrence time controls whether an account effect exists |
| `recurring transaction marks exact schedule once and repeat period fails atomically` | duplicate recurring logging is impossible even across retries |
| `budget transfer preserves exact cents and failed transfer is atomic` | budget/category adjustments cannot partially commit |
| `card payment updates both accounts atomically and reverse restores exact cents` | generalized transfer behavior must update both sides atomically, while reversal remains reconciliation-cutoff aware rather than copying the weaker dedicated helper blindly |
| `failed mixed transaction rolls back documents and outbox rows` | injected SQLite failure leaves no partial domain or receipt state |
| `fractional legacy cents fail closed instead of rounding during migration` | backup/import migration never rounds fractional cents |
| `encrypted v1 backup migrates exact decimal money to payload v2` | legacy numeric input requires exact decimal-text parsing |
| `wrong passphrase and tampering are rejected` | backup cryptography/authentication evidence |
| `conflicting restore is refused atomically before any document is written` | restore preflight and transactionality |
| `legacy exact cent payload migration preserves unknown fields and base hashes` | stored-payload migration may preserve unknown fields for hash continuity, but that is separate from backup acceptance; financial canonical fields must still be exact |
| `advanceNextDueMillis_supportsWeeklyBiweeklySemiMonthlyAndMonthlyEdgeDates` | calendar recurrence vectors include month-end and DST cases |
| `localDayDifference_countsCalendarDaysAcrossDst` | date arithmetic is calendar-aware, not fixed 24-hour arithmetic |

The target need not port unrelated tests for debts, savings goals, coach actions, impulse pauses or reminders in slice one. Those tests remain important for later slices.

## 5. Backup/import compatibility constraints

KindBudget has **two user-facing encrypted backup formats**, chosen by account mode rather than clearly exposed as different product concepts:

| Format | Magic | Source shape | Maximum size | Slice-one recommendation |
|---|---|---|---:|---|
| Local-account document backup | `KINDBUDGET-LOCAL-BACKUP-1` | owner plus `documents[]`; each document has collection, id, canonical payload, timestamps, revision and tombstone flag | 16 MiB | support as the primary import format |
| Signed-in/Firestore record backup | `KINDBUDGET-BACKUP-1` | owner plus `records[]`; each record has collection enum, id and flattened `fields` | 8 MiB | support in the same importer if possible, because a member may not know which format their backup screen produced |

Both cap the payload at 5,000 documents/records as well as bytes. This is also a migration-availability limit: a KindBudget dataset above the applicable cap cannot produce a complete backup through the ordinary exporter, and direct database migration is not an available fallback in slice one. In the local-document format the cap includes tombstones and unsupported collections, not merely importable active ledger rows. Import copy must not imply that every large KindBudget dataset is currently migratable. Both use the same passphrase envelope machinery: PBKDF2-HMAC-SHA256 (600,000 iterations) and AES-256-GCM, a 16-byte salt, 12-byte IV, 16-byte authentication tag, the magic+salt+IV header as associated authenticated data, passphrase length 12–256 UTF-16 code units in the Kotlin implementation, and bounded file size. Plaintext is additionally bounded so ciphertext plus magic/header/tag does not exceed the format cap. The encrypted payload is versioned JSON. Passphrases are exact character sequences: the backup UI does not trim or Unicode-normalize them, so leading/trailing spaces and visually distinct Unicode forms are different secrets. Économie must preserve that behavior for compatibility and make it clear in copy.

### 5.1 Signed-in record-backup mapping differences

The signed-in `FinanceBackup` format differs from the local document format in ways that matter to the importer:

- record ids are outside `fields`; there is no `userId` inside the row and no `payloadVersion`;
- timestamps are millisecond numbers named `createdAt` and `updatedAt`, not payload fields named `createdAtMillis`/`updatedAtMillis`;
- transaction `entryType` is optional; rows written before entry types existed may omit it. Treating absence as expense is a migration inference, not explicit evidence, so it must be counted/shown in preview or the rows quarantined; present values must exactly match a supported enum rather than relying on the transitional format's loose validation;
- recurring `anchorDayOfMonth` is optional; recurring `entryType` validation excludes transfer;
- tombstones, sync lineage and payload canonical hashes are absent;
- unsupported slices still exist (`SAVINGS`, `DEBTS`, `REMINDERS`, registered finance and forecast events) and must be counted rather than imported partially; profile, payday-plan, coach-message and impulse-item state is not represented in this format at all, so its absence is format incompleteness rather than evidence that the member had none; import copy must never claim a complete KindBudget migration from this format;
- validation itself uses finite/integral numeric checks through floating-point conversion in Kotlin. Économie must implement stricter exact integer/decimal parsing rather than copying that weakness. Signed-backup record/owner ids are limited to `[a-zA-Z0-9_-]{1,128}`. Generic string validation permits up to 200 characters for fields whose write paths normally use shorter limits, so overlong account/category/transaction names and labels can be format-valid signed-backup input even though they are not admissible target rows at the stricter target bounds. Transaction amounts likewise have no collection-specific positive ceiling in the current validator beyond generic integral/nonnegative numeric checks, so zero and very large nonnegative values are format-valid signed-backup input even though they are not admissible target ledger rows. Local canonical validation likewise permits zero transaction amounts while capping at 1,000,000,000 cents, and it does not enforce the write-path string lengths at all, so format-valid local rows can also exceed target name/title/note/category bounds. Économie must enforce its own exact positive/type-dependent bounds and count/quarantine format-valid zero/out-of-range rows rather than treating format validation as sufficient;
- the original signed-in restore planner treats linked account/debt/transaction/schedule records as connected snapshot groups and refuses mixed partial restoration. Économie import is different because it never replays balances, but quarantining rows can still make imported history incomplete; preview/copy must say that plainly and must not call a partial import a complete migration.
- signed-in backup collection is not one database transaction snapshot. KindBudget reduces that risk by collecting every collection twice and refusing export when rows change between passes; this is useful evidence that backup snapshots need consistency discipline even though the immutable exported file itself is stable. The local-document backup path is stronger here because `backupDocuments` reads through one Room/database transaction, so its document set is a consistent local snapshot.

Recommended implementation shape: decrypt and validate each format separately, then normalize only the supported rows into one explicitly versioned intermediate import representation. Do not treat the flattened signed-in format as if it were the local canonical payload format.

Import admission needs a different failure policy from native restore:

- envelope, passphrase, authentication, size, version and top-level JSON failures refuse the whole file;
- per-record canonical-shape, unknown-key, malformed-value, duplicate-key or unsupported-linkage failures make those records ineligible rather than silently repaired; conflicting keys are per-record import conflicts: they make those legacy rows ineligible for overwrite-free import and are reported separately, rather than blocking unrelated eligible rows forever. A target-owned tombstone for the deterministic imported id also blocks silent resurrection: the row is reported as tombstoned/conflicting rather than reinserted, unless a future explicit member repair flow restores it;
- one deterministic admission engine must compute exact importable/repairable/quarantined/unsupported counts. It may power an optional dry-run preview, but a clean import does not require a second preview-approval step after the member selected the backup and passphrase. Direct apply still revalidates atomically immediately before commit. Eligibility must be computed as a deterministic dependency closure over valid already-present target rows plus accepted source rows: if an otherwise valid transaction/schedule references an account or category that is neither already valid in the target nor accepted from the source, it becomes dependency-blocked rather than partially imported with stripped linkage. A conflicting dependency is reported/reviewable rather than silently trusting either version. Counts must distinguish direct malformed/conflict outcomes from dependency-blocked rows;
- unless owner mismatch requires the narrow explicit confirmation, accepted rows commit as one atomic import batch or not at all; quarantined rows remain outside Économie and the original backup remains their recovery artifact. The post-commit report shows imported, repaired, quarantined, unsupported and review-required counts;
- native Économie restore can remain stricter because its purpose is exact recovery, not migration triage.

Implementation constraints:

1. Native Économie backup must be a logical, versioned row-level export — never a copy of the live SQLCipher file. It uses an approved random product-local vault-instance identifier stored in the vault and copied into encrypted backup metadata, used only for restore warning/confirmation and never as cross-product identity, telemetry or authorization proof. A fresh/empty restore adopts the backup vault identity; restoring into the same vault is ordinary merge-only recovery; restoring into a different non-empty vault refuses unless the member explicitly confirms that they are merging distinct ledgers, in which case the target keeps its own identity. Backup metadata lacking or contradicting the expected identity shape fails closed. The export needs one consistent database snapshot/read transaction, deterministic plaintext ordering/canonical serialization sufficient for round-trip vectors (ciphertext remains randomized through salt/nonce), explicit format/schema compatibility versions and bounded plaintext size. Restore must fail closed on newer unsupported versions and may migrate older versions only through explicit reviewed pure migration functions with golden vectors; backup compatibility must never become implicit schema drift. Copying the database file would be neither portable across keys/schema versions nor compliant with the no-live-database-file synchronization rule.
2. Native Économie restore follows additive recovery discipline: validate the whole backup first, skip identical rows, refuse the whole restore before any write if any conflicting key exists, create only missing rows and never delete target rows merely because they are absent from the backup. Native minimal tombstones are part of recovery lineage rather than row-deletion instructions: a backup tombstone is restored as tombstone evidence on a fresh vault, but does not delete a live target row; a target tombstone blocks silent resurrection of the same row and must surface as a conflict requiring refusal or explicit reviewed repair. A fresh/empty vault therefore recovers the full snapshot including deletion lineage, while restore into a non-empty vault is merge-only recovery rather than time travel.
3. If compatibility is chosen, implement the envelope exactly and test known vectors generated from the transitional implementation.
4. Do not confuse the legacy magic with a native Économie backup magic. The importer and exporter are separate format paths even if they share cryptographic machinery.
5. Legacy JSON numeric values must be parsed as decimal text or arbitrary-precision JSON numbers. Parsing them through binary floating point and then converting can violate the exact-money rule. The parser must also reject duplicate object keys and enforce explicit recursion/depth limits rather than copying loose last-key-wins or stack-risk behavior; This is stricter than the transitional Kotlin/JSON path, which can already have converted a JSON number before exact decimal conversion; do not copy that weakness.
6. Legacy `payloadVersion` 1 money fields may be decimal major units; payload v2 uses exact cents. Mixed exact/legacy conflicts must fail closed. The signed-in record format keeps top-level version `1` even after exact-money migration; legacy detection is key-presence migration using decimal major-unit field names such as `amount`, `balance`, `creditLimit` and `monthlyLimit`, not a version-number increment. Exact conversion to minor units and APR percent-to-basis-points behavior has source test vectors. Do not confuse that record-format migration with local document `payloadVersion` migration.
7. Fractional cents are invalid, never rounded.
8. Backup validation is stricter than stored-payload migration: `LocalBackupPayloadValidator` re-encodes each supported live payload and rejects noncanonical shape, including unexpected keys. Because comparison is against the complete current codec shape, older local backups that merely lack later-added fields can also be noncanonical even when the decoder could supply defaults; do not assume every payload-v1 local backup is restorable without real legacy fixtures. Slice one should therefore make unknown-key/noncanonical financial records ineligible for import rather than treating them as forward-compatible. Unknown fields inside the older stored-payload migration path are a separate hash-preservation behavior, not importer permission. Whether one bad record quarantines only that record or fails the entire legacy import is governed by the preview/admission policy above.
9. Tombstones in KindBudget local backups are part of the source snapshot. Slice one does not import them as live records and must not use them to delete rows already imported into Économie; count them in evidence. They do not become native deletion lineage automatically because merge-only import is not synchronization and source/target identity is derived rather than shared. Native Économie tombstones created after import are separate target-owned lineage.
10. Imported balances are current only at the backup's `createdAtMillis`, not at import time. Preview must show that snapshot time, warn that later KindBudget activity is absent and guide the member to reconcile accounts after import before treating balances as current. This is a migration-truth requirement, not optional polish.
11. Direct database migration is not the slice-one path. KindBudget's local database is app-private and protected by an Android Keystore-wrapped random database passphrase; Économie neither can nor should read another app's sandbox. The member-visible encrypted backup file is therefore the only portable migration artifact, which means import UX must explain that the member first exports a current backup from KindBudget.
12. `local_mutations` are explicitly derived on restore in KindBudget's own format. Économie slice one has no sync outbox to reconstruct, so mutation lineage must not be represented as sync evidence.
13. Import insertion order is a correctness constraint because the sketch uses immediate foreign keys: accounts/categories/recurring rules must be admitted before dependent transactions, and accounts/categories before recurring rules, or the schema must deliberately use deferred constraints. Import must not depend on source backup ordering.
14. Human-readable export is separate from encrypted backup. The core should generate deterministic UTF-8/RFC-4180 CSV bytes for member-selected activity periods, using exact minor-unit-to-decimal text conversion rather than floating-point formatting. Columns must make civil date versus optional exact instant, entry type, amount/currency, category/account resolution, mood, tax-review metadata, transfer linkage and recurring provenance understandable without exposing secret/key material. Formula-injection mitigation must apply before quoting/spreadsheet use. Export generation is deterministic evidence in the core, but the platform layer owns save/share completion and must report it separately. CSV export is not a backup and cannot be imported back into Économie.

## 6. Platform integration constraints discovered

These are current repository facts that Batch 1/2 must handle.

### 6.1 Core construction

- `Core::open` requires a `Remote` implementation even when a product is local-only.
- The existing `offline::Offline` backend exists but is currently compiled only for tests, `preview` or `shelf` configurations. An accountless Économie feature must either compile a local/offline backend for `economie` or introduce a clearer local remote type.
- Product facades can hide sign-in/sync methods even if the generic `Core` has them. Économie should not expose them.
- Existing vault snapshot/restore support is generic and encrypted. It can support browser/device persistence, but it is not itself a member-facing backup format.

### 6.2 Store/schema

- Existing `Store` uses one SQLCipher database and a legacy global migration chain. Économie must not extend that coupling: Batch 1 introduces composable product-scoped schema/store composition over the same SQLCipher hardening, with schema state in a namespaced migration-ledger table.
- Existing products remain on the legacy linear migration chain until a separate migration-evidence slice; Économie starts clean because it has no deployed vault.
- Schema naming must remain product-prefixed to preserve isolation and review clarity even though scoped migration infrastructure is product-neutral.
- Existing `ledger.rs` is Invest/server-ledger oriented. It must not be reused as Économie's budgeting ledger merely because both involve money.

### 6.3 Product surface and build guards

Adding a product is broader than adding one Rust module. The repository has hardcoded product lists and generated-surface checks in at least:

- `core/dutiva-core/Cargo.toml` feature composition;
- `packages/dutiva_bridge/rust/Cargo.toml`, `rust/src/api/mod.rs` and generated bridge modules;
- `bindings/uniffi/Cargo.toml` if native bindings are included;
- `tool/check_product_features.sh`;
- `tool/check_product_surface.py`;
- `tool/check_native_product_flags.py` including its hardcoded product-count output;
- `tool/check_cross_product_isolation.py` product/application/vault/service-worker expectations;
- `tool/gates_app.sh`, `tool/gate_scope.py` and `tool/pre_push_scoped.sh` product routing;
- `tool/build_web_core.sh` product-feature selection;
- `tool/ci_static_contracts_test.py` static CI expectations;
- root `pubspec.yaml` workspace membership;
- `tool/gen_<product>_bridge.sh` generation scripts;
- `.gitlab-ci.yml` product matrices/gate inputs; because the GitHub-canonical migration is approved direction but not implementation truth in this checkout, Batch 3 must re-check whether CI registration is still GitLab-first or has moved to GitHub Actions before copying any current matrix shape.
- `docs/wiki/Architecture.md` and related implementation-truth documentation in the same commit as the implementation, not afterward.

Économie also needs an explicit error taxonomy. `CoreError` is one shared UI-actionable error type that must not carry secrets or row content, and `tool/check_docs.dart` requires every variant to be named in `docs/wiki/Core.md`. Stable import/refusal codes should map into that taxonomy deliberately rather than leaking validator strings or adding undocumented variants. The likely shape is an `InvalidEconomie(String)` variant using stable snake_case reason codes, consistent with other product variants, while reusing generic `InvalidAmount`/`StoreLocked` only where their existing contract exactly fits. The existing `Overdraft` variant must not be reused as a normal Économie refusal because negative manual cash balances are valid states.

This means Batch 3 cannot be only a few Dart screens. It either needs complete product scaffolding for the platforms the guards expect, or the product must remain unregistered from those guards until scaffolding exists. Registering it prematurely would make static isolation checks fail; leaving it permanently outside them would weaken the architecture.

### 6.4 Flutter/browser scaffolding

Current product apps are expected to have product-scoped Android application IDs, iOS bundle IDs where present, browser vault names, service-worker cache prefixes and web core adapters. Économie needs equivalents such as:

- Android application id `ca.dutiva.economie`;
- iOS bundle id consistent with existing product naming conventions;
- browser vault namespace exactly `economie`;
- service-worker cache prefix `dutiva-economie-`;
- product bridge import `package:dutiva_bridge/economie.dart`.

These names are recommendations for review, not final brand/deployment decisions.

### 6.5 Localization and design

- The bilingual catalogue pattern is one product file such as `packages/dutiva_l10n/lib/economie.dart`.
- User-visible copy must be `{en, fr}` from the start, with self-authored French marked according to repository rules.
- Money display must use shared formatting, not a bare currency symbol or ad hoc concatenation.
- KindBudget progress percentages sometimes use floating-point ratios for presentation. Slice one should prefer integer percent/per-mille calculations or clearly presentation-only ratios; money amounts themselves must never be floating point.

### 6.6 Vault-key and recovery consequences

Existing key infrastructure is already compatible with an accountless product in one important way: neither the native key helper nor the browser vault helper requires sign-in to create or use the SQLCipher key.

- Native apps use `nativeVaultKey`: 32 random bytes are generated once per install and kept in the platform secure store. No account or server is needed.
- Browser apps use `web/vault_store.js`: 32 random bytes are generated once per browser vault and wrapped by a non-extractable WebCrypto key in IndexedDB. No account or server is needed.
- The current product boot flows are account-oriented because they open server-backed product facades and handle emailed sign-in links. Économie must not copy those flows blindly; it needs a boot path with no sign-in link, Supabase configuration, server session or sync requirement.
- Existing copy around key loss often assumes server sync can restore the data. That assumption is false for accountless Économie. Loss of the native secure-store key, browser profile/site data or device itself means the local vault is unrecoverable unless the member has a passphrase-protected backup.
- Therefore backup/restore is not a nice-to-have feature in this slice; it is the primary recovery mechanism. The first-run and settings UX must explain backup importance without dark patterns or fear-driven copy.
- Optional app-lock/passkey hardening is promoted into slice one even though KindBudget did not carry a comparable behavior. Native implementation should reuse the existing `local_auth` pattern; browser implementation should reuse the existing passkey/passkey-PRF vault-hardening pattern where platform support is proven. The lock is member-enabled access friction, never a substitute for SQLCipher, secure key storage or passphrase backup recovery. Unsupported platforms/browsers must show the lock as unavailable or degraded rather than overclaiming. Passkey/key-loss copy must explicitly connect recovery to the member-held encrypted backup.

### 6.7 Rust dependency consequences

- Recurrence is calendar behavior, not fixed-duration arithmetic. `jiff` is already the repository's IANA-calendar dependency and is optional; `economie` will likely need `dep:jiff` rather than introducing another date/time ecosystem. The core already has `member_zone.rs` documenting device/IANA-zone resolution and date-line/DST behavior, plus zone-aware test patterns. Économie should reuse or extend that pattern rather than create parallel calendar utilities. Financial recurrence must not silently fall back to a fixed offset when an IANA zone is required for correct month/semimonthly behavior; lack of zone information should be an explicit degraded/refused state. Hidden local-time behavior remains risky in browser/Wasm, so bindings must make the zone visible to tests.
- KindBudget-compatible backup decryption requires PBKDF2-HMAC-SHA256 and AES-256-GCM. Those algorithms are compatibility requirements; substituting XChaCha20-Poly1305 or another preferred primitive would simply fail to open legacy backups. The current core already uses optional `chacha20poly1305` for Shelf encryption and optional `sha2` elsewhere, but has no approved Économie AES-GCM/PBKDF2 composition. Native Économie backup cryptography must explicitly weigh reusing the importer composition against following the platform's existing authenticated-encryption convention. Exact crate selection is completed in [the backup cryptography review](economie-backup-cryptography-review.md); implementation must still pass the repository's dependency-security, vector and benchmark gates.
- Random IDs can use the existing `uuid` dependency, including deterministic UUIDv5 for import ids.
- Decimal-input exactness should build on the existing core `money.rs` primitives: shared English/French member-number normalization, strict decimal-text parsing and exact wire formatting already exist with tests. Do not write a second parser in the Économie adapter or Flutter UI. `parse_cash_amount` itself is not automatically the right entry point because its existing positivity/scale/ceiling contract serves current cash-entry callers and does not encode KindBudget's type-dependent minor-unit ceilings; reuse the shared normalization/exact-decimal conversion path while applying Économie's own checked minor-unit bounds.
- `rust_decimal` already exists in the core, but it is a representation/library choice rather than permission for repeated conversion. If Économie stores integer minor units, decimal-to-minor-unit conversion must happen once through checked scale/exponent logic.

## 7. Implementation questions this inventory answers

1. **Should imports reuse source document ids?** No; use deterministic derived ids so repeat imports are idempotent without confusing source identity with native identity.
2. **Should blank/missing category references be accepted?** Blank expense/refund categories use the counted uncategorized repair; unresolved nonblank references use exact unique-name repair automatically, while duplicates/no matches become counted uncategorized repairs with original labels preserved. There is no silent duplicate-name inference.
3. **Should auto-logging flags control imported behavior?** No. They remain provenance; exact imported rules default to automation-on because legacy false is an unreliable default rather than proof of deliberate opt-out.
4. **Should debt-linked transactions be imported?** Yes, when otherwise supported, with linkage preserved only as inert provenance and no debt behavior. Future debt functionality must re-review the legacy reduction semantics before activating them.
5. **Should Invest's existing cash ledger be reused?** No. It encodes Invest/server authority semantics rather than Économie's local budgeting ledger semantics.
6. **Can slice one avoid registering product guards?** Not permanently. A core-native product must eventually satisfy the same product isolation/feature-surface guards as other products.
7. **Does Économie need a new localized amount parser?** No. It should extend/use `core/dutiva-core/src/money.rs` as the single conversion path, adding only Économie-specific bounds/minor-unit conversion tests.

## 8. Proposed core API shape

This is a design shape for review, not a final binding contract.

```rust
pub struct EconomieCore { /* owned Core facade */ }

impl EconomieCore {
    pub fn open(db_path: &Path, key: &[u8; 32]) -> Result<Self>;
    pub fn vault_snapshot(&self) -> Result<Vec<u8>>;
    pub fn vault_changes(&self) -> u64;
    pub fn restore_vault_snapshot(db_path: &Path, bytes: &[u8]) -> Result<()>;

    pub fn accounts(&self) -> Result<Vec<EconomieAccount>>;
    pub fn add_account(&self, input: NewEconomieAccount) -> Result<String>;
    pub fn update_account(&self, id: &str, input: EconomieAccountPatch) -> Result<()>;
    pub fn reconcile_account(&self, id: &str, input: EconomieReconciliation) -> Result<i64>;
    pub fn archive_account(&self, id: &str) -> Result<()>;
    pub fn account_summary(&self, at_ms: i64) -> Result<EconomieAccountSummary>;

    pub fn categories(&self) -> Result<Vec<EconomieCategory>>;
    pub fn add_category(&self, input: NewEconomieCategory) -> Result<String>;
    pub fn update_category(&self, id: &str, input: EconomieCategoryPatch) -> Result<()>;
    pub fn archive_category(&self, id: &str) -> Result<()>;
    pub fn budget_month(&self, query: EconomieBudgetMonthQuery) -> Result<EconomieBudgetMonth>;
    pub fn set_budget_allocation(&self, input: SetBudgetAllocation) -> Result<String>;
    pub fn transfer_budget_limit(&self, input: TransferBudgetLimit) -> Result<()>;

    pub fn transactions(&self, query: EconomieTransactionQuery) -> Result<Vec<EconomieTransaction>>;
    pub fn add_transaction(&self, input: NewEconomieTransaction) -> Result<String>;
    pub fn update_transaction(&self, id: &str, input: EconomieTransactionPatch) -> Result<()>;
    pub fn delete_transaction(&self, id: &str) -> Result<()>;
    pub fn evaluate_amount_input(&self, input: &str, locale: AmountInputLocale) -> Result<AmountInputEvaluation>;
    pub fn evaluate_amount_helper(&self, amount_minor: i64, helper: EconomieAmountHelper) -> Result<AmountInputEvaluation>;

    pub fn recurring_rules(&self) -> Result<Vec<EconomieRecurringRule>>;
    pub fn add_recurring_rule(&self, input: NewEconomieRecurringRule) -> Result<String>;
    pub fn update_recurring_rule(&self, id: &str, input: EconomieRecurringPatch) -> Result<()>;
    pub fn process_due_recurring(&self, input: ProcessDueRecurring) -> Result<RecurringAutomationReport>;
    pub fn skip_recurring_occurrence(&self, id: &str, expected_next_due_on: &str) -> Result<String>;
    pub fn log_recurring_occurrence(&self, input: LogRecurringOccurrence) -> Result<String>;

    pub fn erase_product_rows(&self) -> Result<()>;

    pub fn export_backup(&self, passphrase: &str) -> Result<Vec<u8>>;
    pub fn export_activity_csv(&self, query: EconomieCsvExportQuery) -> Result<Vec<u8>>;
    pub fn record_backup_export_saved(&self, input: BackupExportSaved) -> Result<String>;
    pub fn preview_restore(&self, bytes: &[u8], passphrase: &str) -> Result<BackupPreview>;
    pub fn restore_backup(&self, bytes: &[u8], passphrase: &str, options: &RestoreOptions) -> Result<RestoreReport>;
    pub fn preview_kindbudget_import(
        &self,
        bytes: &[u8],
        passphrase: &str,
        options: &KindBudgetImportOptions,
    ) -> Result<ImportPreview>;
    pub fn import_kindbudget_backup(
        &self,
        bytes: &[u8],
        passphrase: &str,
        options: &KindBudgetImportOptions,
    ) -> Result<ImportReport>;
}
```

Design constraints:

- member-entered amounts arrive as text, never as binary floating-point numbers;
- calendar-sensitive inputs explicitly carry an IANA timezone or equivalent client-supplied timezone descriptor. `KindBudgetImportOptions` carries the explicit import timezone plus the legacy-currency confirmation, and the same options must be used for preview and apply. Reconciliation input carries both the exact cutoff instant and the member-intended reconciliation civil date rather than deriving one ambiguously later. Transactions should carry a member-intended civil date plus an optional occurred-at instant: the civil date is authoritative for display/month totals, while a real instant remains useful for ordering and reconciliation-cutoff comparisons. Date-only entries must not gain a fake exact time; legacy instants are compatibility evidence and may be synthetic local noon rather than real event time. Recurring due dates should be civil local dates rather than instants; “today”, period keys and recurrence advancement must not depend on hidden ambient test/runtime timezone state;
- all list/query APIs need bounded paging before large histories exist;
- mutating methods use SQLite transactions internally and return stable ids/reports;
- restore apply must not blindly trust a stale preview: either apply revalidates under the write transaction or preview returns a compare token apply checks. KindBudget import has no mandatory preview approval in the clean path, but direct apply must still validate and compute admission atomically at commit time; optional dry-run previews are informational and never authority. Silent stale-count application is not acceptable;
- writes must be serialized inside the core/store layer. Flutter may call methods concurrently, but Économie must not depend on UI ordering or expose `SQLITE_BUSY` as a normal member-facing failure;
- member-initiated mutations need idempotent client operation ids even before sync exists. The illustrative signatures above are incomplete on this point: implementation must expose the operation id explicitly in every mutating input or as a mutation parameter — including account/category/transaction/rule writes, archive/reconciliation, backup-restore application and KindBudget import application — rather than leaving it implied by a struct definition. They should be opaque client-generated `[a-zA-Z0-9_-]{1,128}` identifiers, consistent with KindBudget’s card-payment operation-id bound rather than semantic user text. A double-tap, binding retry or process retry must not create a second transaction/account/category/rule. Replaying the same operation id with the same canonical payload returns the original result; the same id with different payload refuses rather than overwriting. The idempotency record must commit in the same SQLite transaction as the mutation, otherwise a crash can make a successful write look retryable;
- no sign-in, sync, server verdict or assistant methods appear on this facade;
- PATCH-style inputs need explicit presence semantics so “clear a note” is distinct from “leave unchanged”;
- generated binding types may be simpler than internal Rust types, but no rule moves into the adapter;
- backup evidence must distinguish generation from platform file persistence: the core can prove it generated bytes, but only the Flutter/platform layer knows whether the member-visible file was actually saved. Import/restore receipts can be atomic with their database transaction; export-saved receipts need an explicit post-save call and must not overclaim if that call never happens;
- passphrase handling minimizes copies and zeroizes owned temporary key material to the extent the Rust/binding boundary allows. Compatibility passphrase length validation must count UTF-16 code units, not Rust bytes or Unicode scalar values, because the Kotlin implementation uses UTF-16 `Char` units; passphrases remain exact untrimmed/non-normalized text; the illustrative Rust `&str` is not sufficient evidence of full compatibility because Kotlin `CharArray` can represent arbitrary UTF-16 code-unit sequences, while Rust strings require valid Unicode; final API/password representation needs explicit review before claiming byte-for-byte passphrase compatibility;
- `RestoreOptions` must distinguish an unconfirmed different-vault restore refusal from explicit member-confirmed ledger merge; preview must expose identity mismatch before apply, and apply must revalidate rather than trusting stale preview state. `vault_snapshot`/`restore_vault_snapshot` are platform persistence hooks for the encrypted vault file/OPFS bytes, not the member-visible backup format and not synchronization. They must never be substituted for logical backup/export.
- `erase_product_rows` is not by itself the member-facing erasure claim. Slice one still requires credible leave/erase behavior: the Flutter/platform adapter must close the vault, delete or overwrite its encrypted file/OPFS contents and delete platform secure-store/browser key material before recreating a clean vault. Whether a core row-deletion primitive is also exposed is an implementation detail; SQL row deletion alone is not cryptographic erasure. Member-held backup files are outside this erasure operation by necessity and copy must say so plainly: the app can erase the local vault/keys, not copies the member already exported.

## 9. Proposed schema shape

Exact names may change during implementation review, but product prefixes and strict checks should remain. The approved budget model is effective-dated rather than KindBudget's mutable scalar: category rows classify the bucket, while separate allocation rows carry the exact limit or explicit no-limit state from a `YYYY-MM` effective month forward.

```sql
CREATE TABLE dutiva_schema_migrations (
  namespace TEXT NOT NULL CHECK (length(namespace) BETWEEN 1 AND 40),
  version INTEGER NOT NULL CHECK (version > 0),
  checksum TEXT NOT NULL CHECK (length(checksum) BETWEEN 16 AND 128),
  applied_at_ms INTEGER NOT NULL CHECK (applied_at_ms > 0),
  PRIMARY KEY (namespace, version)
) STRICT;

CREATE TABLE economie_accounts (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL CHECK (length(name) BETWEEN 1 AND 60),
  account_type TEXT NOT NULL CHECK (account_type IN ('chequing','credit_card','savings','cash')),
  currency TEXT NOT NULL CHECK (currency GLOB '[A-Z][A-Z][A-Z]'),
  balance_minor INTEGER NOT NULL CHECK (abs(balance_minor) <= 1000000000),
  credit_limit_minor INTEGER NOT NULL CHECK (credit_limit_minor BETWEEN 0 AND 1000000000),
  legacy_default_account INTEGER NOT NULL DEFAULT 0 CHECK (legacy_default_account IN (0,1)),
  last_reconciled_at_ms INTEGER NOT NULL CHECK (last_reconciled_at_ms >= 0),
  last_reconciled_on TEXT CHECK (last_reconciled_on IS NULL OR last_reconciled_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
  legacy_source TEXT,
  legacy_source_id TEXT,
  archived_at_ms INTEGER,
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms > 0),
  updated_at_ms INTEGER NOT NULL CHECK (updated_at_ms >= created_at_ms),
  CHECK (legacy_source IS NULL OR legacy_source IN ('kindbudget-local-backup-1','kindbudget-backup-1')),
  CHECK ((legacy_source IS NULL) = (legacy_source_id IS NULL)),
  CHECK (legacy_source_id IS NULL OR length(legacy_source_id) BETWEEN 1 AND 128),
  CHECK ((account_type = 'credit_card') OR credit_limit_minor = 0),
  CHECK ((last_reconciled_at_ms = 0) = (last_reconciled_on IS NULL)),
  CHECK (archived_at_ms IS NULL OR archived_at_ms >= created_at_ms)
) STRICT;

CREATE TABLE economie_operations (
  operation_id TEXT PRIMARY KEY CHECK (length(operation_id) BETWEEN 1 AND 128),
  mutation_kind TEXT NOT NULL CHECK (length(mutation_kind) BETWEEN 1 AND 64),
  canonical_payload_hash TEXT NOT NULL CHECK (length(canonical_payload_hash) = 64),
  result_table TEXT CHECK (result_table IS NULL OR result_table IN ('accounts','categories','budget_allocations','transactions','recurring_rules','recurring_occurrences','reconciliations','backup_receipts','import_receipts')),
  result_id TEXT CHECK (result_id IS NULL OR length(result_id) BETWEEN 1 AND 128),
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms > 0)
) STRICT;

CREATE TABLE economie_reconciliations (
  id TEXT PRIMARY KEY,
  account_id TEXT NOT NULL REFERENCES economie_accounts(id),
  previous_balance_minor INTEGER NOT NULL CHECK (abs(previous_balance_minor) <= 1000000000),
  actual_balance_minor INTEGER NOT NULL CHECK (abs(actual_balance_minor) <= 1000000000),
  difference_minor INTEGER NOT NULL CHECK (abs(difference_minor) <= 2000000000),
  reconciled_at_ms INTEGER NOT NULL CHECK (reconciled_at_ms > 0),
  reconciled_on TEXT NOT NULL CHECK (reconciled_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
  operation_id TEXT NOT NULL REFERENCES economie_operations(operation_id),
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms >= reconciled_at_ms),
  CHECK (difference_minor = actual_balance_minor - previous_balance_minor)
) STRICT;

CREATE TABLE economie_categories (
  id TEXT PRIMARY KEY,
  name TEXT CHECK (name IS NULL OR length(name) BETWEEN 1 AND 40),
  semantic_key TEXT UNIQUE CHECK (semantic_key IS NULL OR length(semantic_key) BETWEEN 1 AND 40),
  icon_key TEXT NOT NULL CHECK (length(icon_key) BETWEEN 1 AND 30),
  color_key TEXT NOT NULL CHECK (length(color_key) BETWEEN 1 AND 20),
  currency TEXT NOT NULL CHECK (currency GLOB '[A-Z][A-Z][A-Z]'),
  legacy_source TEXT,
  legacy_source_id TEXT,
  archived_at_ms INTEGER,
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms > 0),
  updated_at_ms INTEGER NOT NULL CHECK (updated_at_ms >= created_at_ms),
  CHECK (legacy_source IS NULL OR legacy_source IN ('kindbudget-local-backup-1','kindbudget-backup-1')),
  CHECK ((legacy_source IS NULL) = (legacy_source_id IS NULL)),
  CHECK (legacy_source_id IS NULL OR length(legacy_source_id) BETWEEN 1 AND 128),
  CHECK ((semantic_key IS NULL AND name IS NOT NULL) OR (semantic_key IS NOT NULL AND name IS NULL)),
  CHECK (archived_at_ms IS NULL OR archived_at_ms >= created_at_ms)
) STRICT;

CREATE TABLE economie_budget_allocations (
  id TEXT PRIMARY KEY,
  category_id TEXT NOT NULL REFERENCES economie_categories(id),
  effective_month TEXT NOT NULL CHECK (effective_month GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]'),
  limit_minor INTEGER CHECK (limit_minor IS NULL OR limit_minor BETWEEN 0 AND 1000000000),
  legacy_source TEXT,
  legacy_source_id TEXT,
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms > 0),
  updated_at_ms INTEGER NOT NULL CHECK (updated_at_ms >= created_at_ms),
  UNIQUE (category_id, effective_month),
  CHECK (legacy_source IS NULL OR legacy_source IN ('kindbudget-local-backup-1','kindbudget-backup-1')),
  CHECK ((legacy_source IS NULL) = (legacy_source_id IS NULL)),
  CHECK (legacy_source_id IS NULL OR length(legacy_source_id) BETWEEN 1 AND 128)
) STRICT;

CREATE TABLE economie_transactions (
  id TEXT PRIMARY KEY,
  title TEXT NOT NULL CHECK (length(title) BETWEEN 1 AND 80),
  amount_minor INTEGER NOT NULL CHECK (amount_minor BETWEEN 1 AND 1000000000),
  currency TEXT NOT NULL CHECK (currency GLOB '[A-Z][A-Z][A-Z]'),
  category_id TEXT REFERENCES economie_categories(id),
  category_name TEXT CHECK (category_name IS NULL OR length(category_name) BETWEEN 1 AND 40),
  mood_tag TEXT CHECK (mood_tag IS NULL OR mood_tag IN ('planned','essential','treat','impulse')),
  note TEXT CHECK (note IS NULL OR length(note) <= 200),
  occurred_on TEXT NOT NULL CHECK (occurred_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
  occurred_at_ms INTEGER CHECK (occurred_at_ms IS NULL OR occurred_at_ms > 0),
  entry_type TEXT NOT NULL CHECK (entry_type IN ('expense','refund','income','transfer')),
  is_pre_tax_income INTEGER NOT NULL DEFAULT 0 CHECK (is_pre_tax_income IN (0,1)),
  is_tax_deductible INTEGER NOT NULL DEFAULT 0 CHECK (is_tax_deductible IN (0,1)),
  tax_category TEXT CHECK (tax_category IS NULL OR length(tax_category) <= 40),
  account_id TEXT REFERENCES economie_accounts(id),
  account_delta_minor INTEGER,
  transfer_to_amount_minor INTEGER,
  transfer_to_account_delta_minor INTEGER,
  transfer_to_account_id TEXT REFERENCES economie_accounts(id),
  reconciliation_adjustment INTEGER NOT NULL DEFAULT 0 CHECK (reconciliation_adjustment IN (0,1)),
  reconciliation_account_id TEXT REFERENCES economie_accounts(id),
  recurring_rule_id TEXT REFERENCES economie_recurring_rules(id),
  recurring_period_key TEXT CHECK (recurring_period_key IS NULL OR recurring_period_key GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
  legacy_source TEXT,
  legacy_source_id TEXT,
  legacy_linked_debt_id TEXT,
  legacy_debt_balance_reduction_minor INTEGER,
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms > 0),
  updated_at_ms INTEGER NOT NULL CHECK (updated_at_ms >= created_at_ms),
  CHECK (legacy_source IS NULL OR legacy_source IN ('kindbudget-local-backup-1','kindbudget-backup-1')),
  CHECK ((legacy_source IS NULL) = (legacy_source_id IS NULL)),
  CHECK (legacy_source_id IS NULL OR length(legacy_source_id) BETWEEN 1 AND 128),
  CHECK (entry_type = 'transfer' OR amount_minor <= 100000000),
  CHECK (entry_type NOT IN ('expense','refund') OR category_id IS NOT NULL),
  CHECK (is_pre_tax_income = 0 OR entry_type = 'income'),
  CHECK (is_tax_deductible = 0 OR entry_type = 'expense'),
  CHECK (mood_tag IS NULL OR entry_type = 'expense'),
  CHECK (tax_category IS NULL OR is_tax_deductible = 1),
  CHECK (account_delta_minor IS NULL OR abs(account_delta_minor) <= 1000000000),
  CHECK (transfer_to_amount_minor IS NULL OR transfer_to_amount_minor BETWEEN 1 AND 1000000000),
  CHECK (transfer_to_amount_minor IS NULL OR transfer_to_account_id IS NOT NULL),
  CHECK (transfer_to_account_delta_minor IS NULL OR abs(transfer_to_account_delta_minor) <= 1000000000),
  CHECK (legacy_debt_balance_reduction_minor IS NULL OR legacy_debt_balance_reduction_minor BETWEEN 0 AND 1000000000),
  CHECK (legacy_debt_balance_reduction_minor IS NULL OR legacy_debt_balance_reduction_minor <= amount_minor),
  CHECK (legacy_linked_debt_id IS NULL OR length(legacy_linked_debt_id) BETWEEN 1 AND 128),
  CHECK (legacy_debt_balance_reduction_minor IS NULL OR legacy_linked_debt_id IS NOT NULL),
  CHECK (account_delta_minor IS NULL OR account_id IS NOT NULL),
  CHECK (transfer_to_account_delta_minor IS NULL OR transfer_to_account_id IS NOT NULL),
  CHECK (transfer_to_account_id IS NULL OR account_id IS NOT NULL),
  CHECK (transfer_to_account_id IS NULL OR transfer_to_account_id <> account_id),
  CHECK ((reconciliation_adjustment = 0) = (reconciliation_account_id IS NULL)),
  CHECK (reconciliation_adjustment = 0 OR entry_type IN ('expense','refund','income')),
  CHECK (reconciliation_adjustment = 0 OR (account_id IS NULL AND account_delta_minor IS NULL AND transfer_to_account_id IS NULL)),
  CHECK ((recurring_rule_id IS NULL) = (recurring_period_key IS NULL))
) STRICT;

CREATE UNIQUE INDEX economie_transactions_recurring_period_unique
  ON economie_transactions (recurring_rule_id, recurring_period_key)
  WHERE recurring_rule_id IS NOT NULL;

CREATE TABLE economie_recurring_rules (
  id TEXT PRIMARY KEY,
  title TEXT NOT NULL CHECK (length(title) BETWEEN 1 AND 80),
  amount_minor INTEGER NOT NULL CHECK (amount_minor BETWEEN 1 AND 100000000),
  currency TEXT NOT NULL CHECK (currency GLOB '[A-Z][A-Z][A-Z]'),
  entry_type TEXT NOT NULL CHECK (entry_type IN ('expense','refund','income')),
  category_id TEXT REFERENCES economie_categories(id),
  category_name TEXT CHECK (category_name IS NULL OR length(category_name) BETWEEN 1 AND 40),
  account_id TEXT REFERENCES economie_accounts(id),
  cadence TEXT NOT NULL CHECK (cadence IN ('weekly','biweekly','semimonthly','monthly')),
  next_due_on TEXT NOT NULL CHECK (next_due_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
  active INTEGER NOT NULL CHECK (active IN (0,1)),
  automation_enabled INTEGER NOT NULL DEFAULT 1 CHECK (automation_enabled IN (0,1)),
  last_logged_period_key TEXT CHECK (last_logged_period_key IS NULL OR last_logged_period_key GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
  anchor_day_of_month INTEGER NOT NULL CHECK (anchor_day_of_month BETWEEN 0 AND 31),
  legacy_auto_log_enabled INTEGER NOT NULL DEFAULT 0 CHECK (legacy_auto_log_enabled IN (0,1)),
  legacy_source TEXT,
  legacy_source_id TEXT,
  archived_at_ms INTEGER,
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms > 0),
  updated_at_ms INTEGER NOT NULL CHECK (updated_at_ms >= created_at_ms),
  CHECK (legacy_source IS NULL OR legacy_source IN ('kindbudget-local-backup-1','kindbudget-backup-1')),
  CHECK ((legacy_source IS NULL) = (legacy_source_id IS NULL)),
  CHECK (legacy_source_id IS NULL OR length(legacy_source_id) BETWEEN 1 AND 128),
  CHECK (entry_type NOT IN ('expense','refund') OR category_id IS NOT NULL),
  CHECK (cadence <> 'monthly' OR anchor_day_of_month BETWEEN 1 AND 31),
  CHECK (archived_at_ms IS NULL OR archived_at_ms >= created_at_ms)
) STRICT;

CREATE TABLE economie_recurring_occurrences (
  id TEXT PRIMARY KEY,
  recurring_rule_id TEXT NOT NULL REFERENCES economie_recurring_rules(id),
  period_key TEXT NOT NULL CHECK (period_key GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
  outcome TEXT NOT NULL CHECK (outcome IN ('logged','skipped','review_required')),
  transaction_id TEXT,
  review_reason TEXT CHECK (review_reason IS NULL OR length(review_reason) BETWEEN 1 AND 64),
  transaction_deleted_at_ms INTEGER,
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms > 0),
  UNIQUE (recurring_rule_id, period_key),
  CHECK ((outcome = 'logged') = (transaction_id IS NOT NULL)),
  CHECK ((outcome = 'review_required') = (review_reason IS NOT NULL)),
  CHECK (outcome = 'logged' OR transaction_deleted_at_ms IS NULL),
  CHECK (transaction_deleted_at_ms IS NULL OR transaction_deleted_at_ms >= created_at_ms)
) STRICT;

CREATE TABLE economie_balance_effects (
  id TEXT PRIMARY KEY,
  account_id TEXT NOT NULL REFERENCES economie_accounts(id),
  effect_kind TEXT NOT NULL CHECK (effect_kind IN ('transaction_post','transaction_edit_correction','transaction_delete_reversal','reconciliation')),
  transaction_id TEXT CHECK (transaction_id IS NULL OR length(transaction_id) BETWEEN 1 AND 128),
  reconciliation_id TEXT REFERENCES economie_reconciliations(id),
  delta_minor INTEGER NOT NULL CHECK (delta_minor <> 0 AND abs(delta_minor) <= 2000000000),
  previous_balance_minor INTEGER NOT NULL CHECK (abs(previous_balance_minor) <= 1000000000),
  resulting_balance_minor INTEGER NOT NULL CHECK (abs(resulting_balance_minor) <= 1000000000),
  operation_id TEXT NOT NULL REFERENCES economie_operations(operation_id),
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms > 0),
  CHECK (resulting_balance_minor = previous_balance_minor + delta_minor),
  CHECK ((effect_kind = 'reconciliation') = (reconciliation_id IS NOT NULL)),
  CHECK ((effect_kind = 'reconciliation') = (transaction_id IS NULL))
) STRICT;

CREATE TABLE economie_vault_identity (
  singleton INTEGER PRIMARY KEY CHECK (singleton = 1),
  vault_id TEXT NOT NULL CHECK (length(vault_id) BETWEEN 16 AND 64),
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms > 0)
) STRICT;

CREATE TABLE economie_tombstones (
  subject_table TEXT NOT NULL CHECK (subject_table IN ('accounts','categories','budget_allocations','transactions','recurring_rules')),
  subject_id TEXT NOT NULL CHECK (length(subject_id) BETWEEN 1 AND 128),
  deleted_at_ms INTEGER NOT NULL CHECK (deleted_at_ms > 0),
  deletion_operation_id TEXT CHECK (deletion_operation_id IS NULL OR length(deletion_operation_id) BETWEEN 1 AND 128),
  created_at_ms INTEGER NOT NULL CHECK (created_at_ms >= deleted_at_ms),
  PRIMARY KEY (subject_table, subject_id)
) STRICT;
```

`economie_operations` is the approved local idempotency/receipt table: unique client operation id, mutation kind, canonical payload hash, created timestamp and optional result reference. It is local idempotency evidence, not sync admission; sync remains explicitly out of scope. `economie_balance_effects` is the approved append-only financial audit table: exact post/edit/delete/reconciliation deltas plus prior/resulting balances, committed atomically with the mutation. It is diagnostic and correction evidence, not an event-sourced runtime authority. `economie_reconciliations` is the approved append-only reconciliation history table. Approved deletion tombstones are minimal lineage rows only — subject table/id, deletion instant and mutation operation evidence, never private row content. They are created atomically when a deletable row such as a transaction is deleted, exported in native backups and erased with the vault. Their purpose is anti-resurrection/recovery lineage across backup-restored forks and future sync onboarding, not authorization or member-visible history.

Additional indexes should support at least transaction history by occurred civil date/instant, category/month totals, account linkage and recurring due order. Active default-account selection uses explicit target-owned device-local state rather than treating the legacy flag as authoritative. Durable receipt tables are required rather than optional because the plan makes backup/import evidence part of the slice. Their exact shape should distinguish export generated/saved, restore previewed/applied/refused and import previewed/applied/refused counts without storing backup plaintext or secrets. Native backup coverage must say whether operation-idempotency and receipt rows are exported. Recommended default is to include them as evidence/state needed for recovery continuity, while recognizing that the export receipt for the backup currently being generated cannot contain itself.

Important schema-review caveats:

- SQLite `CHECK` constraints help but do not replace Rust domain validation.
- The shared store hardening enables SQLite foreign keys; the migration runner should preserve and verify that behavior. Économie uses new composable product-scoped schema composition: a namespaced SQL migration ledger records product namespace, ordered version, checksum and application time; migrations run inside one transaction; once an Économie migration ships, later corrections are new migrations rather than edits to applied migration files, with downgrade/newer unknown schemas impossible/refused rather than improvised. Existing products remain on the legacy linear migration chain in this slice.
- The approved boundary preserves distinct ceilings: stricter ordinary-entry admission while allowing dedicated transfer/card-payment rows up to the 1,000,000,000-cent source ceiling. Import design must not accidentally reject a valid legacy card payment through an oversimplified uniform ceiling.
- Native recurring-generated transactions should carry `recurring_rule_id`/`recurring_period_key` as exact provenance even though legacy imported transactions cannot because KindBudget never stored that linkage. Duplicate prevention remains the rule state/period compare plus durable occurrence-outcome evidence; deleting a logged transaction must not erase that outcome or silently reopen the period. `economie_recurring_occurrences` makes both logs and deliberate skips auditable instead of copying KindBudget's advance-only behavior. Its `transaction_id` is outcome provenance rather than a hard foreign key because slice one removes the transaction row while writing a minimal tombstone; transaction deletion must atomically mark `transaction_deleted_at_ms` and create that tombstone rather than removing the occurrence outcome. Legacy backups contain no durable occurrence/skip-outcome history, so import cannot reconstruct skipped occurrences or any logged occurrences older than the single `last_logged_period_key`. To avoid re-entering unknown occurrence lineage, editing an imported rule backward to a due period already represented by that key — or earlier — should refuse or require explicit member repair/new-rule creation rather than silently enabling duplicates. `last_logged_period_key` is nullable rather than source-compatible blank string because null is the cleaner target representation of “no occurrence logged yet.” Blank legacy keys normalize to null as a counted representation repair, while nonblank keys must already be valid civil dates or the row is ineligible. For native rules it is only a compatibility/cache field maintained atomically from occurrence logging; the durable occurrence-outcome rows are the authority when the two disagree.
- `legacy_*` fields are inert provenance for debt/automation behavior; legacy auto-log flags do not control target automation because exact imported rules default automation-on; legacy tax metadata may populate the promoted member-visible tax-review fields, but still never activates tax-engine behavior. Every importable collection needs the same provenance treatment, not only transactions, so repeat import/audit evidence can distinguish native rows from copied legacy rows even when deterministic ids already prevent duplicates. The pair must be constrained so source and source id are either both present or both absent, with source limited to explicitly supported backup formats.
- `transfer_to_account_id` is nullable because legacy unlinked transfers exist. Domain creation rules can still require a destination for new target transfers while permitting immutable imported one-sided transfer history.
- `transfer_to_amount_minor` future-proofs cross-currency conversion transfers: the primary amount is the source-account amount, while the destination amount may differ in a later multi-currency slice. In CAD-only slice one, a linked target transfer must either omit it as legacy provenance or store the same positive amount on both sides; automatic exchange-rate arithmetic remains forbidden. The approved strict matrix requires both sides to be represented exactly: source and destination deltas are stored as audit evidence even though native creation derives them deterministically from immutable account types. Legacy linked card payments that satisfy the dedicated-payment invariants should have their destination effect normalized exactly at import rather than left ambiguous; rows that do not satisfy those invariants are quarantined. That card-payment coincidence must not become the general transfer model.
- `legacy_default_account` is inert provenance because default-account selection is convenience state, not exact financial truth. Active default-account selection is promoted, but it should be explicit target-owned device-local presentation/convenience state rather than treating imported flags as authoritative or mutating ledger rows. It must reference only an active existing account when used, must be easy to clear/change and must never create hidden account effects.
- `last_reconciled_at_ms = 0` means never reconciled in the source model; requiring a positive timestamp would reject ordinary never-reconciled legacy accounts.
- `occurred_at_ms` is nullable because exact time is not always member input. Native date-only rows use null; legacy rows may preserve a nonnull instant while import evidence treats it as potentially synthetic. Reconciliation logic must use the explicit precision-aware policy above rather than assuming every stored millisecond is real-world exact time.
- Recurring `account_id` must tolerate absent legacy linkage because accountless schedules are valid source behavior; blank source linkage means no account effect and must not become a fabricated account, while unresolved nonblank references are broken linkage. Recurring archive state exists so deleting/pausing an old schedule does not break native occurrence provenance; archived rules cannot log new occurrences.
- Built-in categories are represented by `semantic_key` with no member-entered `name`; user-created categories are the inverse. Migration seeds the uncategorized semantic row, domain rules prevent renaming/archiving it, and display comes from the EN/FR catalogue. A category with no effective allocation row is classification-only/no-limit; an effective allocation row with null `limit_minor` deliberately ends a prior limit from that month forward; explicit zero remains a zero allocation. This avoids hardcoding English `General` as localization truth. The uncategorized built-in is classification, not automatically a budget envelope. Budget totals must never conflate no-limit, null-allocation termination and explicit zero.
- Reconciliation adjustments are ordinary budget/history rows with structured provenance, not account effects: `reconciliation_adjustment` requires a reconciliation account reference while forcing normal account/transfer linkage and delta evidence to null. They remain member-entered corrections and must not be synthesized merely because reconciliation returned a nonzero difference.
- Transaction and recurring `category_id`/`category_name` are nullable because income/transfer labels are not spending-bucket references. Domain validation still requires a real category for new expense/refund entries; imported blank expense/refund rows use the counted uncategorized fallback; unresolved nonblank rows follow the automatic unique-name-or-counted-uncategorized policy. `category_name` is optional denormalized legacy/fallback provenance, never required target truth and never authority over a resolved category id. Non-expense legacy `PLANNED` mood values must be explicitly normalized away before insertion because the schema correctly makes mood expense-only; that normalization belongs in import repair counts.
- Category/allocation schema bounds are import/admission bounds, not necessarily new-write product bounds: legacy backups may admit zero or larger monthly limits than the ordinary new-allocation path. Domain validation must make that distinction explicit.
- Schema currency checks intentionally permit any uppercase three-letter code so storage is multi-currency-safe, but slice-one Rust domain validation must still admit only CAD. Activation of additional currencies requires an explicit ISO-4217-style currency/exponent registry, same-currency consistency rules, currency-grouped budget/account totals and a separately reviewed cross-currency transfer/conversion model; no automatic exchange-rate arithmetic is part of slice one.

## 10. First golden vectors

Batch 1 should start with explicit vectors rather than implementation-first guessing.

Money/input vectors should extend the existing `money.rs` corpus rather than fork it:

- `1`, `1.00`, `1,00`, `1 234,56`, `1,234.56`, `$1,234.56` where accepted by the shared member-number rules;
- reject `0`, negative amounts for transaction magnitude, fractional cents such as `1.001`, multiple decimal marks, malformed grouping and overflow;
- reject or handle legacy numeric JSON exponents according to exact decimal text, never through `f64` arithmetic;
- arithmetic expressions in English/French forms preserve decimal meaning (`12,50 + 4,25` in French input must not become `1,250`-style corruption), reject malformed tokens/division by zero, require exact plain-input cents, and expose rounding-required states for fractional-cent expression results such as division rather than silently rounding;
- split/tax/tip helper ratios scale exact minor units without floating point, return rounding-required states where applicable and never create split transactions.

Account-effect vectors:

- account summary separates liquid cash, savings and positive credit-card owed without cross-card issuer-credit netting;
- asset account + expense decreases balance;
- asset-account expense may cross below zero without overdraft refusal while remaining within explicit storage bounds;
- asset account + refund/income increases balance;
- credit-card account + expense increases amount owed;
- credit-card account + refund/payment transfer decreases amount owed and may preserve negative issuer credit where source semantics allow it;
- new two-account transfer affects both sides atomically with exact numeric deltas `-a/+a`, `-a/-a`, `+a/+a` and `+a/-a` across asset→asset, asset→liability, liability→asset and liability→liability;
- imported linked card-payment transfer preserves exact source/destination behavior;
- imported unlinked legacy transfer is never treated as a guessed two-account transfer;
- a transaction/transfer that would push either account outside explicit balance bounds fails atomically;
- effective-dated budget allocations resolve the latest allocation on/before each query month, preserve historical limits after later changes, distinguish absent/null/zero states and handle month boundaries across explicit timezones;
- budget-limit transfer resolves allocations in the member-chosen effective month, moves exact minor units atomically between active same-currency categories, permits reaching explicit zero, refuses null-destination/cross-currency/archived/oversource moves and is idempotent under operation retry;

Reconciliation vectors:

- the chosen future-dated transaction policy is applied consistently to account effects and budget totals;
- new post-cutoff transaction changes balance;
- an entry exactly at the reconciliation cutoff does not;
- backdated pre-cutoff transaction does not;
- editing a post-cutoff transaction reverses the exact prior effect then applies the new effect;
- deleting a post-cutoff transaction reverses the exact prior effect;
- editing/deleting pre-cutoff entries does not alter the reconciled balance;
- an originally post-cutoff row with missing legacy delta does not gain an effect merely because edited;
- missing legacy deltas are not guessed;
- a nonzero reconciliation difference itself creates no transaction; explicit adjustment entries have no account effect, retain structured provenance, affect budget according to member-chosen type/category and are distinguishable from real account transactions;
- backdated missing transactions entered after reconciliation affect budget/history without re-affecting the reconciled balance.

Recurring vectors:

- weekly/biweekly across DST boundaries;
- semi-monthly from day 1 to 15 and day 15 to next month day 1;
- monthly anchor day 31 across February and short months;
- identical UTC instants produce correct different local period keys/month totals across at least Toronto, UTC-positive, UTC-negative, Kiritimati/Pago_Pago date-line and DST-transition zones, extending existing `member_zone.rs` test patterns;
- quick “today/yesterday” choices resolve civil dates correctly across DST transitions rather than subtracting fixed 24-hour intervals;
- stored civil transaction dates remain stable across member timezone changes even when optional real/legacy instants reinterpret differently;
- recurring period keys are the exact due civil date across cadences, including when local and UTC calendar dates disagree;
- recurrence due dates remain stable civil dates across member timezone changes while “today” is evaluated in the current explicit timezone;
- automatic exact due and catch-up occurrences commit chronologically with deterministic operation identity;
- repeated automatic/manual logging of the same period fails or returns the original exactly-once result;
- deleting a logged transaction preserves the logged-occurrence outcome and does not silently reopen the same period;
- automatic/manual logging after the rule changed fails or becomes review-required rather than silently posting stale terms;
- missed occurrences do not silently create duplicates;
- occurrence date semantics are explicit: automatic exact occurrences use the due civil date as the member-intended transaction date, while review-needed occurrences make any deviation explicit rather than copying KindBudget’s “time when logging happened to run” behavior;
- retried member mutations with the same client operation id return the original result rather than duplicating rows, while same-id/different-payload retries refuse;

Backup/import vectors:

- valid round-trip;
- canonical legacy payload equivalence for Unicode strings, escaped characters, key ordering, numeric exponent forms and trailing zeros;
- restore into a non-empty vault is additive, conflict-refusing and never time-travel deletion;
- fresh restore adopts backup vault identity, same-vault restore merges normally, different-vault restore refuses without explicit confirmation and confirmed merge preserves target identity;
- deleting a transaction atomically removes row content, writes a minimal tombstone and marks any recurring occurrence outcome; restoring/backup round-trips tombstone lineage without resurrecting content;
- wrong passphrase;
- truncated file;
- authentication-tag tampering;
- non-ASCII passphrase compatibility and Unicode/length semantics against vectors generated from the Android/Kotlin implementation before Rust compatibility is claimed; a desktop OpenJDK 17 probe was consistent with UTF-8 password encoding for accented/space/emoji examples, but that is not Android/Conscrypt evidence and is not a substitute for device vectors;
- leading/trailing-space and visually similar non-normalized passphrases remain distinct;
- unsupported version/magic;
- fractional legacy cents;
- conflicting legacy exact/inexact money fields;
- import reporting exposes backup snapshot time/staleness in dry-run or direct-post-commit evidence;
- legacy income/card-payment sentinel categories are not inserted as spending-category references;
- legacy `general` fallback maps to the built-in uncategorized semantic category rather than a user-created English row;
- unresolved nonblank category with exactly one active name match is applied as a counted automatic repair, duplicate/no-match rows become uncategorized with original labels preserved and exact ids remain authoritative;
- optional dry-run preview and direct automatic import use the same deterministic admission engine; owner mismatch requires explicit confirmation and apply revalidates atomically before commit;
- repeated import idempotency, including the same logical row seen through both legacy backup formats without a false provenance conflict, contingent on first proving source-row identity stability or defining an explicit fallback identity rule;
- same source key with changed content refuses rather than overwriting;
- rows absent or tombstoned in a later KindBudget backup never delete target rows;
- imported current balances are not reduced/increased again by replaying historical transaction deltas;
- unsupported collections counted;
- debt-linked transaction imports as inert provenance without balance/budget/debt behavior;
- legacy `autoLogEnabled` values remain visible provenance while exact imported rules default automation-on.

Human-readable export vectors:

- exact decimal text is emitted from integer minor units without binary floating-point formatting;
- comma, quote, newline, leading formula-like characters, Unicode and control-shaped cell content are escaped/mitigated deterministically;
- rows sort deterministically and date-only rows do not gain fabricated exact times;
- tax-review totals sum only explicitly flagged/member-entered rows and carry no tax-advice claim;
- generated-byte receipts remain distinct from confirmed platform save/share receipts.

## 11. Remaining implementation-level unknowns

Batch 1 founder design review resolved the major architecture boundaries. These remain implementation, copy, fixture or later-batch validation details rather than unresolved founder-level direction:

- precise Économie wrapper/tests around existing `money.rs` decimal-boundary primitives and exact integer minor-unit conversion;
- exact backup cryptography crate choice and zeroization expectations;
- final passphrase representation across Rust/UniFFI/Flutter, including whether arbitrary UTF-16 code-unit sequences must be supported or explicitly documented as outside compatibility evidence; User-visible string length bounds need the same explicit unit contract across Dart UTF-16, Rust Unicode scalar/text and SQLite `length()` semantics rather than three accidental limits;
- whether any concrete companion/native surface justifies activating native UniFFI scaffolding; the approved default is Flutter/frb only;
- whether browser persistence is part of the first executable milestone or a follow-on validation milestone;
- exact platform-by-platform app-lock/passkey capability matrix and passkey-PRF recovery evidence;
- exact product copy for unsupported-import collections in English and French;
- exact implementation/copy for vault-local owner-comparison pseudonyms, including multiple owners inside one backup, unknown owners and repeated-import confirmation receipts;
- exact category rename/display semantics for historical transactions and recurring rules when both an id and denormalized label exist;
- exact active mood UX copy/filtering semantics; valid imported legacy expense mood tags remain visible as exact historical member-entered tags rather than mere hidden provenance;
- exact preview wording and future migration handling for inert debt-linkage provenance;
- exact reconciliation follow-up UX copy/flow ordering, including how the member chooses missing backdated entries versus an aggregate adjustment and how duplicate adjustment creation is prevented;
- exact default-account device-local lifecycle: platform namespace, stale-reference clearing after archive/erasure/restore and whether the preference is shared across form factors on one device;
- exact treatment of archived accounts/categories in current summaries, historical month views, pickers and backup/export;
- exact ordinary-entry versus transfer/card-payment amount ceilings, including valid legacy rows above the ordinary-entry ceiling;
- exact implementation validation of the approved destination-delta storage model and legacy card-payment admission invariants, while preserving the approved asset/liability transfer matrix above;
- exact edit constraints for imported legacy one-sided transfers;
- implementation feasibility evidence for supporting both approved KindBudget backup formats in the same importer, especially real signed-in/local fixtures; real legacy local-backup fixture breadth is also unresolved because canonical-shape validation may reject older missing-field payloads even when exact-money migration succeeds;
- exact implementation evidence for the approved future-date boundary: new ordinary future-dated entries are rejected, while valid legacy future-dated history/import behavior and any balance effects are explicitly counted and tested rather than accidentally copying KindBudget;
- exact review-item presentation/copy for ambiguous recurring occurrences and automatic catch-up summaries;
- whether imported `last_logged_period_key` is materialized as a transaction-less legacy occurrence-outcome row or remains rule-field compatibility evidence for duplicate prevention;
- final validation of the recommended civil-date transaction/recurrence representations and exact import-time epoch conversion, including the unavoidable missing-original-timezone limitation for legacy rows;
- exact same-day ordering/refusal policy for civil-date-only transactions around reconciliation cutoffs, including legacy synthetic-noon instants;
- whether recurring refund/income/expense support is enough for slice one and recurring transfer remains explicitly deferred;
- exact effective-dated allocation correction UX, including whether editing a past effective month requires additional warning/audit evidence and how one-month-only temporary adjustments are represented;
- the later multi-currency activation design: supported currency registry/exponents, currency-grouped budget presentation and exact cross-currency transfer/conversion representation;
- exact arithmetic-expression grammar/rounding-confirmation UX and the precise Rust exact-rational or decimal representation used before final minor-unit admission;
- exact presentation semantics for refund-heavy net credits in monthly budget use and uncategorized/no-limit versus explicit-zero budget display;
- whether starter categories are semantic built-ins or one-time localized user rows, how starter seeding remains idempotent across restore/import and whether starter templates create effective allocations or classification-only categories;
- exact human-readable CSV column set/period selection, plaintext warning copy and aggregate labels for active/imported tax-review metadata;
- exact export receipt lifecycle across core byte generation and platform file-save confirmation;
- native Économie backup size/row limits and whether they should exceed KindBudget's 8/16 MiB and 5,000-record compatibility caps after measurement;
- exact native backup coverage for operation-idempotency rows and historical import/restore/export receipts;
- exact vault-identity migration behavior if future backup versions predate identity metadata, plus precise member copy for same-vault recovery versus confirmed different-vault merge;
- exact tombstone subject scope beyond transactions, backup conflict presentation and future sync onboarding semantics for pre-sync tombstones;
- whether local-document and signed-record backups use stable identical row ids for the same logical row; if not, cross-format idempotency needs a carefully bounded logical fingerprint or member-confirmed matching rule rather than falsely assuming id stability.
