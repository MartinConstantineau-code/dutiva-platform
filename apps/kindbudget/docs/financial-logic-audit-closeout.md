# KindBudget financial logic audit closeout — 2026-12-21

This is the single authoritative closeout for the financial-logic audit based on `main` commit `9f8f7a1683b2dd317a45065e7d1b004eaec6d10d`. It supersedes and replaces the draft `logic-audit-remediation` and `logic-audit-followup` notes. It describes the implemented calculation policy, evidence boundaries, integrity model, validation and release constraints. It is not financial, tax, legal or credit advice.

## 1. Executive summary

The remediation makes KindBudget more conservative and transparent rather than larger. The main user-visible outcomes are:

- monthly budget room, confirmed cash, debt/card balances, savings allocations and forecasts are distinct concepts;
- financial arithmetic uses exact integer cents and basis points internally and at storage/API boundaries, with decimal input converted once at entry boundaries;
- debt/card payments distinguish cash paid from tracked-balance reduction, permit legitimate zero-principal-reduction payments, use optional real statement dates, and never infer interest allocation from APR;
- recurring entries use stable occurrence IDs and atomic schedule advancement;
- Brain Dump and receipt split batches are atomic and use immutable owner-scoped operation journals;
- manual transaction, debt-payment and card-payment rewards are written in the same transaction as the financial record, preventing reward duplication on a retry after a missing acknowledgement;
- credit-card balances are signed, so issuer credits are no longer clipped to zero;
- backup restore is component-aware, does not reapply historical deltas to restored snapshots, does not overwrite conflicting existing records, and resumes through re-preview instead of blind rollback;
- Smart Drop applies reviewed high-impact changes atomically with immutable receipts and conservative undo;
- Fresh Start no longer hides historical activity or fabricates available cash;
- onboarding and the changed Brain Dump flow have English and Canadian French resources;
- Coach receives explicit evidence boundaries and is constrained from inventing missing facts or treating estimates as bank truth.

The app remains a manual planning and record-keeping product. It does not connect to banks, move money, verify payment completion, calculate actual tax liability, decide credit, diagnose users, or guarantee financial outcomes.

## 2. Calculation and recommendation policy

### 2.1 Money representation

`BudgetMoney` is the conversion boundary for financial amounts. User input must have at most two decimal places and is converted once to integer cents. Runtime models, public repository APIs, Firestore fields, backup payloads, calculations and undo evidence use exact cents or basis points. Summation, reserves, account deltas, goal totals, payment amounts, backup restore and CSV tax summaries use integer cents or explicit fixed-precision conversion. Overflow-prone totals and linked reversals use checked addition. Decimal-dollar formatting occurs only at display, prompt, CSV and legacy hash/migration compatibility boundaries.

Rounding policy:

- input with more than two decimal places is rejected where exact entry is required;
- legacy serialized decimal values are converted once during exact-schema migration;
- daily pacing uses integer division and never rounds upward;
- tax reserve is a user-configured planning percentage, not calculated tax owed.

### 2.2 Monthly plan, Safe-to-Spend and cash evidence

Monthly room is a spending-plan calculation. It is not money on hand.

- Category limits take precedence when present; the `monthlyIncomeCents` field is the fallback monthly budget/plan.
- `incomeBaselineMonthlyCents` is a separate actual-income baseline used for onboarding/template validation and explanations.
- Recorded income does not automatically increase a manual budget plan.
- Fresh Start changes the user's routine/planning baseline only; it does not erase or hide spending.
- The large Safe-to-Spend pace uses the remaining days in the calendar month. The misleading faster payday-pace interpretation was removed because payday does not reset or fund the monthly plan.
- Bill and tax reserves are explicit conservative reductions where configured.

`PersonalCashPlan` computes observed liquid cash only when the evidence is recent enough and reconciled. Savings accounts and positive card balances are not spendable cash. Seven-day balance freshness is a product freshness policy, not a research-derived constant. Missing, stale, unreconciled or inconsistent evidence produces an unknown answer rather than a fabricated exact cash figure.

### 2.3 Bills and recurring transactions

Recurring schedules are records of expected activity, not bank execution. Auto-log is opt-in. Each rule/period has a deterministic transaction document ID. The transaction write and schedule advancement happen atomically, with the existing schedule reread and validated. Background and foreground processing therefore cannot intentionally create two entries for the same occurrence. A changed or already advanced schedule is rejected for review instead of silently overwritten.

Automatic recurring detection and Radar surface possible duplicates or repeated patterns for user review. The app does not infer that a bill was paid merely from similar names or amounts. Exact unique payment evidence can satisfy a bill reserve only when amount/title/due-day evidence is unambiguous.

### 2.4 Debt and credit cards

Debt logic distinguishes:

- cash paid;
- the portion reducing the tracked balance;
- minimum-payment reserves;
- statement closing/due dates;
- credit-card balances in the account ledger.

Optional statement close/due dates are used when valid. A payment on the closing date is not guessed to belong to the following statement. Expired paid statements conservatively reserve the last known minimum and ask for updated information. Statement dates more than 90 days apart or otherwise inconsistent are rejected. APR remains only an estimate input; the app does not derive issuer-specific interest allocation, fees, promotional rates or minimum-payment formulas.

Linked debt/card payment rows are atomic with balance changes. Reversal validates the linked row, amount, reduction, account/card type and reconciliation cutoff. Overpayment of a positive credit-card balance may produce a negative signed issuer-credit balance. Attempting to pay a card that already has no positive balance is rejected pending reconciliation. Legacy rows without reliable links are not retroactively matched by name.

Debt payoff simulation remains a simplified snowball/avalanche estimate: monthly APR/12 interest, fixed minimums and a 360-month cap. It is an educational scenario, not a creditor payoff quote.

### 2.5 Savings and registered accounts

Savings goals are bookkeeping allocations. They do not mean the app or a bank moved money. Cash-backed sweeps and resisted-purchase allocations use a transaction guard that rereads the observed profile, accounts, goals, debts, reminders and schedules before writing; stale observed documents reject the allocation. This is stronger than blind client writes but is not a complete bank ledger and cannot detect newly created unrelated records or real bank changes.

Registered TFSA/FHSA/RRSP logic stores user-entered dated room snapshots and entries in exact cents. Contribution room is not authoritative CRA room. Restore invalidates matching room snapshots when entries are restored. The UI repeatedly requires verification against current CRA/institution records.

### 2.6 Forecasting and payday planning

Forecasts are exact-cent scenario arithmetic using dated assumptions. They are not predictions. Outgoing items are applied before same-day income for conservative lowest-balance reporting. Duplicate assumptions and uncertainty remain visible.

Payday planning is a planning snapshot only. Saving it does not change account balances, transaction history, monthly budget, registered room or debt state. Version/edit-token checks protect the single current plan from stale-client overwrite. Users explicitly choose which recorded obligations to copy so known costs are not counted twice.

### 2.7 Patterns, recommendations and personalization

Recommendations are deterministic priority rules plus constrained AI explanation. They are not scientific diagnosis and do not use engagement optimization.

- Home selects one practical next action, prioritizing urgent obligations and missing/invalid financial setup.
- ADHD-pattern observations require repeated dated evidence and are phrased as user-reviewable patterns.
- The 90-day pattern window, 120-day recurrence lookback, three observations, recurrence tolerances, and starter-budget weights are product heuristics, not scientifically validated thresholds.
- Impulse cooling requires the user's own reasons and does not infer a disorder or moral failing.
- Coach receives verified profile, cash, debt and plan evidence; uncertainty is explicit; actions are tap-to-confirm and schema-validated.
- Debt repayment choices present trade-offs. Highest-interest ordering can reduce interest in simplified scenarios; smallest-balance ordering can provide earlier completion feedback. Neither is universally correct for every person.

## 3. Data integrity model

### 3.1 Implemented guarantees

- Firestore transactions are used for linked financial mutations where multiple records must change together.
- Recurring occurrence writes use deterministic IDs and transactional schedule advancement.
- Brain Dump batches use stable user-review batch IDs, deterministic row IDs, canonical payload hashes and immutable owner-scoped operation journals. All rows and first-commit rewards share one transaction.
- Receipt split totals must match the receipt total exactly in cents before submission, and split rows are written as one atomic batch rather than independent partial writes.
- Manual transaction, debt-payment and card-payment retries reuse stable operation IDs within the active session. Deterministic row IDs allow an identical committed operation to be acknowledged without applying twice. Rewards are part of the same first commit.
- Credit-card payment reversal is atomic and validates the exact payment shape before deleting/reversing it.
- Brain Dump batch undo/redo is atomic for unassigned expense rows and refuses partial or inconsistent batches.
- Smart Drop uses deterministic row IDs and immutable receipts, validates all selected items before writing, and refuses undo if target records changed.
- Backup export double-reads server-confirmed data and rejects changing/pending snapshots. Restore groups connected financial records atomically.

### 3.2 Important limits

Client-authored journals and receipts cannot prove to security rules that every journal field corresponds to every financial write. A malicious owner client can still write individually valid records outside a trusted operation boundary. Complete protection requires trusted server-side execution (for example Cloud Functions or another backend), not only client logic and Firestore rules.

Operation identity for manual/debt/card flows is currently in-memory and same-session. If the app process is destroyed after a commit but before acknowledgement, the user must review Activity rather than blindly retrying. The repository refuses exact deterministic duplicates where it can recognize them, but it cannot read the user's intent.

Savings-goal contributions, reward unlocks, some planning mutations, some legacy undo/redo paths and non-batch imports still lack universal durable operation journals. Repeating an allocation after an ambiguous acknowledgement can be ambiguous with a deliberate second allocation. Firestore document transactions are atomic, but atomicity alone does not make every business operation idempotent.

Bulk deletion of unrelated transactions remains a multi-operation flow and is not one global atomic ledger reversal. Account deletion versus concurrent rule creation cannot be made fully race-proof client-side without backend enforcement or a locking/version design.

## 4. Backup and restore policy

Backup files are encrypted with a passphrase-derived authenticated envelope. Android Auto Backup remains disabled. The Firestore account format and the local-owner document format use different authenticated headers; the app detects the format from the header rather than the file name.

Firestore restore behavior:

1. validate schema, ownership, bounds and links;
2. server-read current records;
3. treat byte-equivalent existing records as idempotent skips;
4. refuse conflicting existing records rather than silently overwrite;
5. group connected cash accounts, cards, debts, linked payments and recurring schedules;
6. restore each connected group atomically and never split groups larger than 400 records;
7. restore registered accounts before entries and invalidate the matching room record in the entry transaction;
8. retain confirmed independent groups after interruption and require re-preview to resume;
9. never infer missing historical links by name matching;
10. never blindly delete uncertain committed state as a rollback.

Timestamp comparison truncates Firestore timestamps to milliseconds because portable backups store millisecond precision. Money values are canonicalized numerically before comparison. Registered contribution-room statements are deliberately not exported as restorable authority from the Firestore account format.

Local-owner backup behavior is specified in `docs/local-first-architecture.md`: it covers the complete owner-scoped local document snapshot, restores missing IDs only, refuses conflicting existing records, rewrites the random local owner for fresh-device recovery, derives final-state sync mutations, and commits the validated restore in one Room transaction.

The 400-record connected-group refusal is retained. Splitting such a group could mix a stored balance snapshot with transactions already included in that balance. A safe resumable design would require a trusted backend migration journal; it was not added merely to remove the limit.

## 5. Firebase security and deployment

`firestore.rules` enforce owner isolation, collection schema, financial bounds, immutable operation journals, one-way Smart Drop receipt transitions, owner-only backup-relevant shapes, registered-account references, forecast/payday revision checks and credit-card signed balances.

Known rule limitations:

- rules cannot deeply iterate every nested Smart Drop receipt `changes` entry;
- rules cannot prove cross-document business correspondence for client-authored journals;
- rules cannot distinguish a safe client reversal transaction from a raw delete when both contain the same final document operations;
- older clients may not understand newer linked-payment fields;
- account-deletion administration must include immutable receipts/journals in a trusted deletion path.

Recommended deployment order:

1. keep production rules unchanged until the release candidate passes the full emulator and Android validation matrix;
2. test representative legacy documents from every supported app version in the emulator, especially transactions without linked-payment fields and recurring rules with legacy anchors;
3. deploy the backward-compatible rules first only after that legacy compatibility check;
4. release the Android app that understands linked payments, signed card balances, statement dates and operation journals;
5. monitor permission-denied and sync-error reports before broad rollout;
6. rollback by restoring the prior rules file and prior app version together if either side is incompatible; do not roll back only one side without checking schema assumptions;
7. never test against real user financial records; use synthetic records only.

No production rules were deployed by this audit.

## 6. Research and evidence boundaries

Sources used to shape policy:

- FCAC credit-card statement and payment information: statement period, minimum, due date, interest and issuer allocation differ by product.
- FCAC debt repayment guidance: required payments must be protected and repayment ordering involves trade-offs.
- FCAC emergency-fund guidance: buffers are built gradually according to capacity.
- CFPB cash-flow budgeting material: timing of income and obligations matters independently of calendar-month totals.
- CFPB financial-coaching research: coaching should be organized around the person's circumstances and goals; this does not prove an app reproduces human coaching outcomes.
- Karlan et al., *Getting to the Top of Mind*: reminders can support savings in some contexts; excessive or compulsory reminders are not justified.
- Research on financial decision-making in adults with ADHD supports accessible design and reduced friction at group level, not purchase-based diagnosis.

No arbitrary app threshold is described as scientifically validated. Canadian account limits, tax rates and eligibility are not hardcoded as current legal truth. Province sales-tax estimates remain simple planning estimates and not tax advice.

## 7. Accessibility, localization and visual policy

The changed onboarding and Brain Dump copy is resource-based in English and Canadian French. Mood labels in Brain Dump are localized. Saving blocks accidental dismissal so a user does not lose a retryable batch. Touch targets remain at least 48 dp in the changed controls. Existing calm/low-stimulation visual direction, themes and large-text behavior are preserved.

Remaining preexisting dynamic strings, toasts and analytics text are not fully localized. A native Canadian French review and physical-device accessibility pass remain required before claiming complete bilingual accessibility. Robolectric visual smoke coverage is a rendering regression check, not a substitute for physical-device validation.

## 8. Validation performed in this remediation environment

Environment: Android Gradle build with JDK 21, Android SDK, Node/Firebase emulator with JDK 25, synthetic data only.

Final validated results:

- `JAVA_HOME=/home/ubuntu/tools/jdk21 ANDROID_HOME=/home/ubuntu/android-sdk ANDROID_SDK_ROOT=/home/ubuntu/android-sdk ./gradlew testDebugUnitTest assembleDebug --console=plain --no-daemon`: success; 20 suites, 134 tests, 0 failures, 0 errors, 0 skipped;
- debug APK produced at `app/build/outputs/apk/debug/app-debug.apk` (77 MB, SHA-256 `ca416b8e012356a7e59dc30fdfe2726bc6527bc1f3b417356242b36d187dea1d`);
- `JAVA_HOME=/home/ubuntu/tools/jdk25 npm run test:firestore`: 21 tests passed, 0 failed;
- `JAVA_HOME=/home/ubuntu/tools/jdk21 ./gradlew lintDebug --console=plain --no-daemon`: success, 0 SARIF findings;
- static repository checks: Coach, forecast, payday, personal UI contrast/localization, reliability/backup, JSON, JavaScript syntax and `git diff --check` passed after updating static checks for the new resource/backup architecture;
- visual smoke tests are included in the 134 unit/Robolectric tests and generate nonzero screen captures.

No GitHub CI workflow exists in this repository.

## 9. Not performed / remaining limitations

- no live bank verification or account aggregation;
- no real Firebase project runtime test because a real `google-services.json` is intentionally absent;
- no physical Android device validation in this final remediation environment;
- no production deployment;
- no real user outcome study or validation with neurodivergent participants;
- no actual CRA, FCAC or creditor account verification;
- no trusted server-side mutation journal yet;
- no comprehensive multi-device offline conflict simulation using the Kotlin repository client;
- no complete French/native accessibility audit;
- no migration of real legacy production data.

Do not claim otherwise in release notes or marketing.

## 10. Recommended next engineering work

1. Add trusted server-side operation execution/journaling for savings allocations, rewards, imports, backup restore and destructive operations.
2. Add Kotlin-client emulator tests for lost acknowledgement, retries, undo/redo, concurrent devices and offline recovery.
3. Add production-like legacy migration fixtures before rules deployment.
4. Complete physical-device visual, accessibility and Canadian French review.
5. Run consent-based outcome research with diverse users before making efficacy claims.
