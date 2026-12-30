# KindBudget full-feature restoration inventory

**Status:** accepted restoration inventory companion, 2026-12-29
**Parent plan:** [Économie restoration programme](economie-restoration-plan.md)

Detailed source/feature inventory for reconciling the old KindBudget feature set with the unified Dutiva/Économie architecture. The parent plan is the decision summary; this inventory preserves the feature-family evidence and conflicts.

## Founder-approved direction so far

- Preserve the KindBudget experience, rebuilt cleanly inside Dutiva's design, language, privacy and exact-money architecture.
- Restore as much of the full old feature set as practical, prioritizing automation and Coach before deeper debt/savings/planning accuracy.
- Coach inference: on-device where possible plus optional member-owned/provider-controlled OpenAI-compatible endpoints; no Dutiva-hosted AI initially and no Firebase AI reuse.
- Sensory target: voice, receipts/camera, screen glance and Coach together.
- Platform strategy: Android-first for full sensory capability; honest manual/share/upload fallbacks elsewhere.
- Sensory attachments may be saved locally in encrypted form, but backups carry only notes/metadata, not image/audio binaries.
- Attachment retention choices: 30 days, 90 days, 1 year or indefinite; default 90 days. Entry deletion asks whether to keep or delete attachments.
- AI prepares entries/actions for review; deterministic exact rules may auto-commit.

## Feature families found in the old KindBudget implementation

### 1. Everyday ledger and account truth

Already partially represented in Économie Batch 1/2:

- cash accounts: chequing, savings, cash, credit-card liability;
- manual reconciliation/freshness;
- expense, refund, income and transfer entries;
- budgets/categories and recurring rules;
- exact account deltas, operation receipts, balance-effect audit and tombstones.

Still missing or needing reconciliation:

- mood tags (`planned`, `essential`, `treat`, `impulse`);
- pre-tax-income and tax-review flags/categories;
- title/category preservation and legacy compatibility details;
- savings goals/jars and debt items linked to entries;
- recurring bill reminders/subscription radar;
- fallback monthly income/plan settings;
- exact safe-to-spend calculation surface;
- undo/redo/action-history UX semantics.

### 2. Home/Today experience

- calm Today-first screen with one large safe-to-spend estimate or honest unavailable state;
- one contextual primary action, progressive detail, focus/detail modes;
- daily check-in ritual, fresh-start payday flow, affordability preview, quick pins;
- monthly trend, bill/budget cues, savings visual reminders, streak/reward surfaces;
- Android safe-to-spend widget and gentle notifications.

Architecture notes:

- safe-to-spend cannot be truthful without debts, savings goals, bills, tax reserve, fallback monthly plan and reconciliation freshness;
- rewards/streaks are separable presentation/preference data; the founder approved restoring the full reward system in a later wave, while accessibility/low-stimulation interaction still needs explicit design;
- widgets/notifications are platform integrations outside the portable core, with deterministic core-derived inputs.

### 3. Goals, savings and debt

- savings goals/jars, target/current amounts, pace calculations, deposits/withdrawals;
- debt items, APR/minimum payment/paid-off state, payoff simulator, snowball/avalanche strategy;
- goals/debt screen and visual trackers;
- links between ledger entries and savings/debt effects.

Architecture notes:

- these belong in exact deterministic core domain logic, not UI-side arithmetic;
- debt and savings effects must be represented as exact ledger/audit effects, not inferred client-side mutations;
- this is deeper planning accuracy; Wave R2 needs only simple exact record targets, while truthful Coach affordability/safe-to-spend context waits for Wave R3.

### 4. Recurring, bills, payday and forecast workflows

- recurring rules with auto-logging and reminders;
- bill/subscription reminders and bill review;
- payday allocation workflow: assign available cash to obligations/priorities without moving real money;
- planned dated items: expense, income, tax reserve, savings, TFSA/FHSA/RRSP;
- cash-flow forecast with same-day outgoing-before-income rule and shortfall detection.

Architecture notes:

- recurring automation is already approved as deterministic exact auto-commit;
- payday and forecast are scenario/planning models and must never claim bank truth;
- forecast/registered-account integration is deeper planning accuracy.

### 5. Canadian planning and registered accounts

- optional province/territory context and Canadian formatting;
- standard sales-tax estimate previews;
- TFSA/FHSA/RRSP account nicknames and exact entry ledgers;
- user-confirmed contribution-room snapshots and cautious room estimates;
- statutory marginal-bracket reference and disability-benefit resource links;
- private document recognition for Canadian tax forms;
- first-home/mortgage, retirement and investing education workspaces.

Architecture notes:

- rules must remain dated, source-linked, non-advisory and fail closed outside verified years;
- no live CRA/bank verification or personalized securities/tax advice;
- sensitive document recognition still runs locally as a warning/interpretation safeguard, but a member-explicitly saved document is then treated like other encrypted attachments;
- these features are large and mostly belong after the core automation/Coach foundation unless needed as context.

### 6. Coach and AI automation

- voice/typed brain-dump multi-item expense parser;
- receipt OCR and parser;
- Smart Drop universal file/media/text extraction and sorting into expenses, bills, savings, debts, buckets and income updates;
- Calm Coach chat with financial context, memory, action cards and suggested operations;
- Live Screen Glance on Android with MediaProjection, local OCR and a capture flow whose artifacts are transient unless the member saves them;
- impulse shield / Kind Mirror reflection;
- weekly gentle money story;
- deterministic ADHD pattern detection and tax radar;
- share-to-Coach and Interac text parsing.

Architecture notes:

- old implementation depends on Firebase AI Logic and Firestore; this cannot be reused directly;
- approved path is deterministic first, on-device model where possible, optional member-owned OpenAI-compatible endpoint, no Dutiva-hosted AI initially;
- AI prepares reviewable actions only; deterministic exact rules may auto-commit;
- sensitive Canadian document detection remains a local warning/interpretation safeguard; explicit member save determines attachment retention and AI use remains member-initiated;
- screen glance is Android-specific; other platforms need manual/share/upload fallback.

### 7. Sensory attachment/data handling

Newly approved direction:

- attachments may be retained locally in encrypted form;
- backups include notes/metadata but not image/audio binaries;
- retention is global user choice: 30 days, 90 days, 1 year or indefinite, default 90 days;
- entry deletion asks whether to keep or delete attachments.

Unresolved implementation consequences:

- attachment blobs need encrypted local file/blob storage outside the logical backup payload;
- metadata must clearly distinguish missing/unavailable attachment content after restore;
- erasure must remove blob files as well as database rows;
- attachment access needs deterministic authorization/ownership rules in core/facade, not ad hoc file paths in UI.

### 8. Backup/export/sync/account surfaces

Old KindBudget had:

- Google sign-in, Firestore continuity/sync, Google Drive sync;
- passphrase-encrypted backups;
- CSV export;
- conflict resolution and multi-device sync machinery.

Économie/Dutiva direction:

- accountless local-first first, no expansion of Firebase/Google managed-backend dependence;
- encrypted backup/restore and exact CSV are already implemented in Batch 2;
- sync is not approved for Économie slice/restoration yet;
- auth/account screens are out of scope unless a separate sync/account decision is made.

### 9. Rewards, streaks and neurodivergent support

- spark tokens, reward animations, rewards vault, celebrations;
- gentle streak calendar;
- impulse cooling timers and saved amounts;
- dyslexia spacing, text scaling, low-stimulation mode, haptics, palette/theme controls.

Architecture notes:

- accessibility and low-stimulation preferences align strongly with Dutiva's design rules;
- rewards/gamification are approved for restoration as a later full system, but their interaction with accessibility and low-stimulation controls must be explicit;
- reward state is product-local and exact, but not financial truth.

## Main architecture conflicts requiring explicit reconciliation

1. Full sensory retention conflicts with simple logical backups; resolved as device-only attachments plus metadata-only backups.
2. Coach context requires deeper financial entities even though deeper accuracy was sequenced later; Wave R2 therefore includes simple exact bill/savings/debt record targets while deeper accuracy remains Wave R3.
3. Screen glance is inherently Android-only; other platforms need degraded honest flows.
4. Google/Firebase sync/auth cannot be copied; Économie remains accountless/local-first until a separate sync decision.
5. Rewards/streaks are approved for restoration in a later wave; their prominence must be reconciled explicitly with accessibility and low-stimulation controls rather than silently weakened.
6. Canadian planning has strict dated-source and non-advice boundaries; it should not be weakened merely to recreate old screens.

## Founder sequencing amendment

The founder chose sensory/Coach interface first even if early advice is less informed, then refined Wave R1 into a fully polished offline ledger shell before the sensory/Coach suite. The founder also amended the strict no-guessing boundary: bounded AI-generated provisional affordability/safe-to-spend estimates may appear in Wave R1 only with strong uncertainty disclosure and the detailed safeguards in [the Wave R1 plan](economie-wave-r1-shell.md). Exact deterministic safe-to-spend remains Wave R3 scope, and provisional interpretation must not cause automatic actions or appear certain.
