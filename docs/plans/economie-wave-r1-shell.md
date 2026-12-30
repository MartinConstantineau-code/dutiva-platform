# Économie Wave R1: polished offline ledger shell

**Status:** proposed implementation plan, 2026-12-29
**Parent plan:** [Économie restoration programme](economie-restoration-plan.md)
**Applies to:** Dutiva Économie `apps/economie/`, its scoped Rust core surface, Flutter bridge and shared design/language packages
**Implementation status:** in progress; shell scaffolding, guided setup/appearance, ledger essentials, planning operations, history/data controls, deterministic Activity intelligence have evidence; bounded AI insight implementation has mixed evidence with model-backed enablement deferred; final validation/polish remains open

This plan turns the approved restoration programme into the first implementation wave. In ordinary terms, Wave R1 should produce the first Économie app a person can actually open and use: a calm KindBudget-style money app that works offline, keeps accurate manual records, explains uncertainty honestly and does not depend on Google, a bank connection or a Dutiva account.

Wave R1 is no longer a minimal skeleton. The founder chose to fully polish the offline ledger experience before sensory capture and the full Coach suite begin. The one deliberate exception is a bounded AI-generated spending-insight surface inside Activity, because the founder explicitly asked for AI interpretation and provisional prediction in this wave.

## 1. Founder-approved product decisions

These decisions govern Wave R1:

1. Fully polish the offline ledger experience before starting sensory/Coach implementation.
2. First launch uses a short guided wizard covering the first account, optional monthly plan/income and optional suggested buckets. Suggestions remain reviewable member choices.
3. Do not prompt for backup creation during setup. Backup, restore, export and erase controls live quietly in settings/data.
4. Until the exact safe-to-spend model exists, Today emphasizes tracked cash position. It must be clearly labelled as member-maintained ledger cash, not live bank truth and not exact safe-to-spend.
5. Account, bucket, budget, recurring and reconciliation management appears contextually from the place where it is useful rather than through a rigid extra section structure.
6. Reconciliation is a friendly check-this-account flow inside each account, without constant stale-balance warnings.
7. Quick entry keeps expense mood selection visible. Tax-review flags, exact time and notes are tucked behind advanced details.
8. A small controlled set of calm accent palettes is available in both light and dark themes, using design tokens and accessibility contrast rules.
9. Explicit low-stimulation/reduce-motion controls are included in Wave R1.
10. Activity includes strong search/filtering, factual category/mood/monthly summaries and pattern intelligence.
11. AI-generated interpretations and predictions are in scope for Wave R1, subject to ADR-0047 evidence gates.
12. Relevant transaction titles and notes may be included for richer AI-generated insights.
13. AI insight consent is revocable and per execution mode. Member-owned outside endpoints require clear disclosure that data leaves the device, identify the endpoint and explain the kinds of transaction details that may be included.
14. The earlier strict no-affordability-guessing rule is amended. Wave R1 may include provisional affordability/safe-to-spend estimates even while deeper facts are missing, provided uncertainty is strongly disclosed.
15. The interface uses the word **Buckets** for spending groups, backed by exact core category and budget-allocation records.

## 2. Member-facing scope

### 2.1 First-run experience

The first-run wizard should be short and calm:

- explain that Économie is local-first and does not connect to a bank;
- create the first account with an exact opening balance;
- optionally enter monthly plan/income baseline information where the existing core can represent it honestly;
- offer suggested buckets as reviewable choices, never hidden truth;
- choose language/follow-system behavior, theme, calm accent palette and low-stimulation preference;
- finish without pushing backup creation.

The wizard must be skippable where skipping does not create misleading financial state. It must not create fake accounts, fake balances or hidden member categories.

### 2.2 Today

Today is the calm home base:

- one clear tracked-cash-position hero, labelled as manual ledger cash;
- concise account position, including archived nonzero disclosure where relevant;
- one primary quick-add action;
- contextual access to account details and the friendly check-this-account flow;
- a quiet menu entry for settings/data;
- no fake safe-to-spend hero and no implication of live bank synchronization.

AI-generated provisional affordability or safe-to-spend estimates must not replace the exact tracked-cash hero. Where they appear, they must be visually and verbally separate as uncertain interpretation.

### 2.3 Activity

Activity is the accurate record and understanding surface:

- stable paged transaction history rather than unbounded loading;
- search and filters for type, account, bucket, mood, tax-review state, date and text where the core contract supports them;
- factual summaries by bucket, mood and month;
- explainable deterministic pace/trend observations;
- transaction edit/delete flows that respect exact correction, reversal and reconciliation-cutoff rules;
- contextual management of buckets, budget allocations and recurring items;
- bounded AI-generated insights after consent and capability checks.

Deterministic facts must remain visible beside AI interpretation. AI wording is not allowed to overwrite or hide the underlying exact numbers.

### 2.4 Goals and Coach previews

Goals and Coach remain part of the exact four-destination KindBudget structure. In Wave R1 they are richer non-functional previews:

- they explain the kinds of help planned in ordinary language;
- they do not claim working AI, sensory capture, automation, dates or availability;
- they do not include fake interactive controls;
- Coach may point to the limited Activity insights as the only currently available AI-assisted surface once that surface exists.

### 2.5 Quick entry and editing

Transaction entry uses a KindBudget-style bottom sheet:

- expense, refund, income and transfer entry;
- exact amount expressions and helper factors through the core, with explicit confirmation whenever rounding is required;
- visible expense mood selection;
- account and bucket pickers appropriate to the entry type;
- advanced area for notes, exact time and tax-review metadata;
- transfer destination behavior constrained by the strict core matrix;
- edit/delete flows that explain corrections and reversals in member-friendly language.

Manual entry should remain fast even when AI insight is unavailable.

### 2.6 Accounts and reconciliation

Each account has a contextual detail/management surface:

- edit/archive/restore behavior through the core;
- exact balance and reconciliation history;
- friendly check-this-account flow for entering the presently observed balance;
- honest explanation when a correction affects only post-cutoff state or when ordering is ambiguous;
- no constant red stale warnings.

### 2.7 Buckets, budgets and recurring items

Bucket and budget management must make the existing exact core usable:

- create/edit/archive/restore buckets;
- effective-dated monthly limits;
- exact budget-limit transfers only where both sides have explicit limits;
- clear distinction between no row, no limit and explicit zero;
- recurring expense/refund/income rules;
- deterministic automatic posting where exact automation is enabled;
- review-required occurrences, manual logging and skipping;
- pause/resume/archive behavior without rewriting logged history.

The interface says **Buckets**; technical identifiers may continue to say categories.

### 2.8 Settings/data

The quiet Today menu opens settings/data:

- encrypted backup export;
- backup preview/restore with merge/conflict explanation;
- exact CSV export;
- generated/save/share/discard artifact receipt completion;
- erase-local-data flow with irreversible-action confirmation;
- language, theme, calm accent palette and low-stimulation controls;
- AI insight execution mode, consent, endpoint configuration and revocation;
- no backup setup pressure during onboarding.

### 2.9 Appearance and accessibility

Wave R1 includes:

- shared Dutiva light/dark foundations;
- a small controlled set of calm accent palettes in both modes;
- explicit low-stimulation/reduce-motion controls;
- keyboard, mouse, trackpad and touch support;
- bottom navigation on phones and navigation rail on wide windows;
- adaptive native controls and platform-appropriate motion;
- EN/FR parity and no emoji in product copy;
- text/control contrast at the repository accessibility floor.

Palette choice must never become a reason to bypass design tokens or maintain one-off hard-coded colours.

## 3. AI-generated insight boundary

### 3.1 Purpose

The AI surface interprets already recorded spending. It may use relevant transaction titles and notes, grouped totals, exact deterministic summaries and trend calculations. It may write natural-language interpretation that deterministic templates cannot express well across open-ended member-entered text.

It is not the full Coach chat, sensory capture system, Smart Drop or action engine. Those remain Wave R2 scope.

### 3.2 Execution and consent

Execution follows ADR-0047 and the approved restoration programme:

- no Dutiva-hosted AI initially;
- on-device inference where capability and evidence permit;
- optional member-owned/provider-controlled OpenAI-compatible endpoints;
- no Firebase AI reuse;
- revocable first-use consent per execution mode;
- explicit stronger disclosure before using an outside endpoint;
- endpoint credentials remain vault-only, endpoint-bound and never synchronized to Dutiva;
- deterministic insight/facts remain available when no model is available or consent is absent.

### 3.3 Grounding and output control

Before implementation, the AI surface needs a written grounding contract and golden evaluation evidence. The implementation direction is:

- assemble a bounded exact context packet in the core: deterministic totals/trends plus only relevant transaction rows needed for the requested insight;
- identify which facts grounded each interpretation;
- use structured output or equivalent validation rather than trusting free-form hidden state;
- reject or fall back when output lacks evidence, overstates certainty, invents numbers or attempts action authority;
- show deterministic facts beside the interpretation;
- record enough local audit metadata to explain what mode was used without storing secrets;
- never silently write ledger entries, memories, budgets or recurring rules from an insight.

### 3.4 Provisional affordability and prediction

The founder has amended the earlier strict rule. Wave R1 may include AI-generated provisional affordability/safe-to-spend estimates even before the deeper exact model exists. Safeguards are mandatory:

- label them as provisional/uncertain every time;
- disclose important missing inputs such as bills, debts, savings goals, tax set-asides and stale reconciliation;
- never present them as exact safe-to-spend, bank truth or permission to spend;
- never use them for automatic writes or autonomous actions;
- keep the exact deterministic safe-to-spend calculation as Wave R3 scope;
- stay within budgeting/cash-flow coaching; no securities, investment-product or registered-account recommendation claims belong in Wave R1.

### 3.5 ADR-0047 evidence gates

The AI-generated insight surface may not ship merely because it is desired. Wave R1 must produce evidence that:

1. the task uses genuinely open vocabulary or open-ended interpretation that deterministic templates cannot adequately cover;
2. grounding inputs and reproducibility are defined;
3. deterministic fallback behavior exists and is tested;
4. authorization, consent, endpoint, budget/logging and credential controls are implemented;
5. deterministic implementation is insufficient for the approved experience.

A small deterministic-versus-model evaluation harness with golden EN/FR fixtures is the expected evidence. If the evidence fails, deterministic insights still ship and the model-backed surface remains disabled or deferred.

## 4. Core and implementation architecture

### 4.1 Existing reusable surface

Batch 1/2 already provide the exact scoped foundation:

- encrypted Économie vault;
- accounts, buckets/categories, budgets, transactions, recurring rules and reconciliation;
- exact amount-expression/helper evaluation;
- backup/restore/CSV artifacts and receipts;
- transaction paging;
- Flutter Rust Bridge product glue.

Wave R1 must use these rules rather than reimplementing them in Flutter.

### 4.2 Expected additions

Implementation may require narrowly scoped additions in the core/facade/bridge:

- aggregation and deterministic Activity summary/pattern queries;
- filter/search query contracts where database filtering is needed for large histories;
- product-local setup/preference state where it is durable product state rather than platform UI preference;
- AI insight context assembly, consent/mode state, structured result validation and audit metadata;
- generated catalog entries and shared package support needed by the new app.

Any new durable financial rule belongs in the Rust core. Flutter remains a thin client.

### 4.3 App structure

Create the complete `apps/economie/` scaffolding expected by repository guards in the same implementation batch as feature registration. The app should follow the existing thin-client pattern:

- a product `CorePort`-style abstraction over `package:dutiva_bridge/economie.dart`;
- an in-memory fake core for widget tests;
- adaptive shell/navigation;
- shared design, localization and accessibility packages;
- platform wiring for opening the encrypted vault and completing file save/share receipts.

## 5. Implementation slices

The wave should land in reviewable slices rather than one large untestable application drop:

1. **Scaffolding and shell:** app registration, navigation, design/language wiring, Today/Activity/Goals/Coach structure and honest previews.
2. **Guided setup and appearance:** first-run wizard, palette selection, low-stimulation controls and settings/data shell.
3. **Ledger essentials:** accounts, buckets, quick transaction entry, editing/deletion, transfer behavior and exact amount helpers.
4. **Planning operations:** budget allocations/transfers, recurring rules, review occurrences and friendly reconciliation.
5. **History and data controls:** paged Activity history, backup/restore/export/erase and artifact completion.
6. **Deterministic Activity intelligence:** search/filtering, factual summaries, pace/trend insights and explainable evidence.
7. **AI insight evidence and surface:** context contract, consent/mode controls, deterministic fallback, golden evaluation, then the bounded model-backed insight surface.
8. **Polish and validation:** EN/FR, light/dark/palette, phone/wide/browser adaptation, reduced motion, keyboard/mouse/touch and final gates.

Slices may be further split if review size requires it, but documentation, core, bridge and app wiring that belong together must land together.

## 6. Explicitly out of scope in Wave R1

- voice capture, receipt/camera flow, Smart Drop and screen glance;
- full Coach chat, Impulse Shield/Kind Mirror, weekly stories and tax radar;
- exact safe-to-spend calculation based on bills/debts/savings/tax reserve/reconciliation freshness;
- savings-goal, debt and payday/forecast modeling beyond what the current exact ledger already supports;
- Canadian registered/tax planning surfaces;
- rewards, notifications and widget;
- legacy KindBudget import;
- synchronization, accounts, Google/Firebase/Drive continuity or bank/provider integration;
- copying transitional Kotlin/Firebase implementation patterns.

## 7. Validation expectations

Use the narrowest meaningful gates for each implementation slice, expanding when shared infrastructure changes. Before Wave R1 is called complete, expected evidence includes:

- Économie core feature tests and clippy;
- product feature-composition shard;
- regenerated Flutter bridge checks and `dutiva_bridge` analysis;
- `apps/economie` format/analyze/widget tests over the fake core;
- phone and wide layouts, English/French, light/dark and representative calm palettes;
- explicit low-stimulation/reduce-motion behavior;
- backup/restore/export/erase UI behavior over the real core where practical;
- compiled browser shell evidence where the environment supports it, or an explicit unresolved evidence gap;
- deterministic insight tests and AI golden evaluation evidence before enabling the model-backed surface;
- documentation, wording, assistant and validation-index checks applicable to the touched files.

Real-device testing remains valuable but is not the default blocker when emulator/browser/widget evidence is available; any untested platform gap must be stated plainly.

## 8. Documentation consequences

When implementation begins, current implementation truth moves to the wiki in the same commits as code. This plan remains an execution plan, not evidence that behavior exists. The parent restoration programme and this plan must be updated if any boundary here changes.
