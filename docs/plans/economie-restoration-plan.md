# Économie restoration programme: KindBudget experience rebuilt core-native

**Status:** accepted active plan, 2026-12-29
**Supersedes:** the forward-looking product-scope portions of [Économie slice one](economie-slice-one.md); implemented Batch 1/2 facts and still-valid exact ledger decisions remain in force
**Companion inventory:** [KindBudget restoration inventory](economie-restoration-inventory.md)
**Decision records:** [ADR-0043](../adr/0043-platform-public-surface.md), [ADR-0044](../adr/0044-experience-accessibility.md), [ADR-0045](../adr/0045-local-first-storage-backend.md), [ADR-0046](../adr/0046-identity-privacy-security.md), [ADR-0047](../adr/0047-ai-speech-autonomy.md), [ADR-0056](../adr/0056-product-consolidation.md)
**Implementation status:** no restoration-wave implementation has started; Batch 1/2 core ledger, facade, backup/export and Flutter bridge work remain the foundation

This plan records the founder-approved expansion of Économie from a narrow ledger shell into a clean restoration of the KindBudget product experience. The objective is not to copy the transitional Kotlin/Firebase application. It is to preserve the experience and feature breadth the founder valued while rebuilding the product inside Dutiva's exact-money, local-first, bilingual, privacy and thin-client architecture.

## 1. Product direction

Économie should feel like KindBudget where that experience was strong:

- Today-first, calm presentation with one clear primary action;
- the four top-level destinations **Today**, **Activity**, **Goals** and **Coach**;
- quick bottom-sheet transaction entry with advanced fields tucked away;
- sensory and conversational automation that reduces manual entry;
- low-friction review rather than heavy accounting workflows;
- Canadian/CAD-first language and formatting;
- full English/French parity through the shared Dutiva catalogues.

The implementation must be cleaner and more accurate than the transitional app:

- all durable financial rules live in the Rust core behind the Économie facade;
- Flutter renders, collects input and invokes core operations only;
- exact integer minor-unit money remains authoritative;
- deterministic rules automate where exact and reversible;
- AI/sensory interpretation prepares reviewable drafts and never silently writes financial history;
- no Firebase, Google sign-in, Firestore, Firebase AI, Google Drive or other managed-backend expansion;
- no live bank/provider integration or claim that manual ledger state is bank truth.

## 2. Approved restoration waves

The restoration is large and must remain evidence-gated. The approved wave order is:

### Wave R1 — shell foundation

Build the real `apps/economie/` product scaffolding and connect the implemented Batch 1/2 core surface. The detailed execution scope is [Wave R1: polished offline ledger shell](economie-wave-r1-shell.md).

Included:

- adaptive KindBudget-style shell with Today, Activity, Goals and Coach destinations;
- quiet settings/data entry on Today rather than a fifth top-level destination;
- backup, restore, exact CSV export and erase-local-data controls using the implemented Batch 2 surface;
- quick bottom-sheet transaction entry with mood visible and advanced fields tucked away;
- accounts, member-facing buckets/categories, effective-dated budget allocations, recurring rules, reconciliation and transaction history;
- a polished offline ledger experience before the sensory/Coach suite begins;
- factual Activity summaries plus bounded deterministic and AI-generated pattern interpretation under the detailed Wave R1 evidence gates;
- bilingual/dark/light/adaptive/accessibility foundations through shared packages, including controlled calm accent palettes and explicit low-stimulation controls;
- Goals and Coach initially visible only as honest previews where their real functionality is not yet implemented.

This wave is necessary product foundation, not a minimal throwaway skeleton. It should be complete enough to make the already-built exact ledger feel reliable and polished before sensory/Coach implementation begins.

### Wave R2 — full sensory and Coach suite

Target the full KindBudget sensory/Coach experience together rather than a capture-only subset:

- typed and spoken brain-dump entry;
- receipt camera/photo flow with local OCR first;
- Smart Drop text/file/media sorting;
- Android Live Screen Glance through explicit MediaProjection consent;
- honest manual/share/upload fallbacks on platforms that cannot support live screen capture;
- Calm Coach chat with financial context, action cards and reviewed one-tap actions;
- Impulse Shield / Kind Mirror reflection;
- weekly gentle money story;
- deterministic spending-pattern nudges and tax radar;
- simple exact record targets for expenses, recurring bills, savings items/goals, debts, budget buckets/categories and income-baseline updates so Smart Drop is functionally complete rather than a demo.

Coach execution follows ADR-0047:

- deterministic implementation first where vocabulary is closed;
- on-device inference where capability and evidence permit;
- optional member-owned/provider-controlled OpenAI-compatible endpoints;
- no Dutiva-hosted AI initially;
- no reuse of KindBudget's Firebase AI path;
- model proposes, deterministic code disposes.

Early Coach and AI-generated insight may have thinner financial context before Wave R3. They must disclose that missing context. The founder has amended the earlier strict no-guessing rule for Wave R1: bounded provisional affordability/safe-to-spend estimates may be shown only under the uncertainty, grounding and no-automatic-action safeguards in [the Wave R1 plan](economie-wave-r1-shell.md). Exact deterministic safe-to-spend remains Wave R3 scope.

### Wave R3 — everyday accuracy

Restore the truthful everyday financial model after the sensory/Coach target is underway:

- savings goals/jars and their exact ledger effects;
- debt items, minimum payments and exact debt-payment effects;
- recurring bill reminders/subscription radar;
- fallback monthly spending plan and member-entered income baseline;
- member-configured tax reserve behavior;
- reconciliation-freshness policy;
- exact safe-to-spend calculation and honest unavailable states;
- deeper Today/home calculation details and next-action behavior.

Safe-to-spend remains a manual planning estimate, never bank truth. It must fail closed or disclose missing/stale inputs rather than inventing confidence.

### Wave R4 — payday and forecast workflows

Restore planning workflows after everyday accuracy exists:

- payday allocation workflow as manual planning only;
- dated planned items for expense, income, tax reserve, savings and registered-account categories where applicable;
- exact cash-flow scenario forecasts;
- same-day outgoing-before-incoming shortfall behavior;
- explicit copy that forecasts are scenario arithmetic, not predictions or bank balances.

### Wave R5 — Canadian planning surfaces

Restore advanced Canadian planning only after the core money model is stable:

- optional province/territory context;
- dated statutory sales-tax and marginal-bracket references;
- TFSA/FHSA/RRSP account nicknames, activity and member-confirmed room snapshots;
- cautious registered-room estimates with invalidation semantics;
- private Canadian document recognition safeguards;
- first-home/mortgage, retirement and investing education workspaces;
- source-linked, dated, non-advisory copy that fails closed outside verified years.

### Wave R6 — rewards, notifications and widget

Restore platform engagement surfaces as a separate later wave:

- the full KindBudget reward system, including spark tokens, unlockable animations, celebrations and prominent incentives;
- gentle streak/reward surfaces;
- proactive nudges and notifications, opt-in by default with separate controls by type;
- Android safe-to-spend widget, showing only appropriately fresh/honest state;
- interaction with accessibility and low-stimulation controls must be explicit rather than silently dropping the approved reward behavior.

## 3. Sensory attachment and conversation data decisions

The founder approved the following data-handling boundaries:

1. Sensory attachments may be saved locally in encrypted form for later review.
2. Attachments are device-only: native encrypted backups carry notes/metadata but not image/audio binary content. Restore copy must state clearly that those attachments cannot be recovered through backup.
3. Attachment retention is a setup choice: 30 days, 90 days, 1 year or indefinite; default 90 days. Erasing local data always deletes attachments.
4. Deleting an entry with attachments asks whether to keep or delete the attachments. Kept attachments remain governed by the retention policy and erasure.
5. Once the member explicitly chooses to save a detected sensitive tax/financial document, it is treated like any other encrypted attachment under those rules. AI use remains member-initiated rather than automatic background inference.
6. Raw Coach conversation retention is a setup choice: 30 days, 90 days, 1 year or indefinite; default 90 days.
7. Whether retained raw Coach conversations are included in encrypted backups is a separate setup choice, off by default. Confirmed memories and ordinary financial records still follow normal backup fidelity.
8. Confirmed long-term memory records remain subject to Dutiva's provenance/scope/consent/expiry rules; raw conversation retention does not weaken them.

Implementation consequences:

- attachment blobs require encrypted local storage outside the logical backup payload;
- database metadata must distinguish present, missing, expired and never-backed-up attachment content;
- erase-local-data must delete both database rows and blob files;
- attachment access must be core/facade-governed rather than ad hoc UI file access;
- backup receipts and restore previews must disclose attachment limitations.

## 4. Automation and Coach authority boundaries

AI/sensory parsing may prepare entries and one-tap action proposals, but it does not silently write financial history. The member reviews drafts before they are applied. Deterministic exact rules, especially recurring due/catch-up occurrences already approved in Batch 1, may auto-commit under their operation receipt and audit rules.

Smart Drop income semantics are founder-amended relative to the transitional documentation: after member review, an income update changes both the income baseline and the monthly spending plan. Because the member reviewed the update, that change is treated as intentional rather than hidden automatic plan expansion.

Proactive nudges are opt-in by default and separately controlled by type. Background deterministic recurring automation is not a nudge and does not require notification opt-in.

## 5. Platform and currency boundaries

- Android is the first full-sensory target because live screen glance is technically available there through explicit MediaProjection consent.
- Other platforms receive honest manual/share/upload fallbacks; no false cross-platform parity claim.
- Voice and camera/receipt support must use platform capability detection and explicit degraded states.
- Existing Dutiva voice/device-AI packages are the preferred integration points where they fit, subject to Économie product isolation and facade design.
- The interface is CAD-first, while the schema/API preserve exact multi-currency capability. There is no exchange-rate conversion or cross-currency inference.
- Sync, multi-device pairing, accounts and legacy KindBudget backup import are deferred. The first restoration is one-device local-first with encrypted backups.

## 6. Architecture dependencies by layer

| Layer | Consequence |
| --- | --- |
| Core schema | Wave R2/R3 requires new product-scoped tables for attachments/metadata, Coach conversations/memories, sensory draft/action receipts, simple savings/debt/bill records, income/plan settings and later forecast/payday/Canadian planning state. |
| Core domain | Exact savings/debt/bill effects, safe-to-spend, payday/forecast and registered-room arithmetic must be deterministic core logic, not UI calculations. |
| Backup/export | Existing logical backup remains authoritative for ledger/domain state, but attachment binaries are explicitly excluded; backup copy/receipts must disclose that limitation. |
| Flutter bridge | Product bridge surfaces must expose bounded core operations and capability/status objects; generated glue remains generated. |
| Flutter app | Thin client implements KindBudget-style experience, review flows and platform fallbacks without owning financial rules. |
| Platform integrations | Android MediaProjection, OCR, microphone/speech, camera, notifications and widget need explicit capability/failure states. Browser/iOS/desktop behavior is honest rather than forced parity. |
| AI/runtime | On-device and member-owned endpoint routing follows ADR-0047; no Dutiva-hosted AI and no Firebase AI. Structured model output is validated before use. |
| Privacy/security | Sensory artifacts, conversations and memories need retention, deletion, backup-inclusion and audit semantics before implementation claims. |
| Documentation/evidence | Each wave needs validation evidence, browser/platform capability matrices and documentation updates in the same change series. |

## 7. Explicitly deferred or rejected

- legacy KindBudget encrypted-backup import is not prioritized; start fresh is the approved first-restoration posture;
- multi-device sync, pairing, accounts and Google/Firebase/Drive continuity are deferred;
- bank/provider integration and real-money movement are out of scope;
- Dutiva-hosted AI is not activated;
- copying Kotlin/Firestore/Firebase structures is rejected;
- faking unavailable sensory capability, AI intelligence, affordability, safe-to-spend or cross-platform parity is rejected.

## 8. Success criteria for the restoration programme

The programme is successful when a person can:

1. use a local-first Économie app that recognizably preserves KindBudget's calm Today/Activity/Goals/Coach experience;
2. capture and review financial information through voice, receipts, Smart Drop, screen-assisted context and Coach without silent AI writes;
3. save and manage sensory attachments under explicit encrypted-local retention/deletion rules;
4. understand exactly what is device-only, what is backed up and what cannot be restored;
5. use accurate everyday debt/savings/bills/monthly-planning behavior and a truthful safe-to-spend estimate once Wave R3 lands;
6. use payday, forecast and Canadian planning tools with explicit scenario/non-advice boundaries once their waves land;
7. use rewards, notifications and widget surfaces as a later coherent wave rather than scattered half-implemented extras;
8. do all of the above without Firebase/managed-backend expansion, hidden hosted AI, floating-point money or false claims about bank truth and platform support.

## 9. Near-term execution posture

The next implementation batch is Wave R1 shell foundation. Wave R2 design must continue in parallel enough to avoid shell decisions that would obstruct sensory/Coach restoration, but implementation remains incremental and evidence-gated. Repository documentation must be updated whenever a wave decision changes; this plan is the active product-scope truth until superseded.
