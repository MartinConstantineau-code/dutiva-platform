# ADR-0056 — Product consolidation and transitional apps

**Status:** accepted
**Date:** 2026-12-29
**Consolidates:** ADR-0042 and the transitional-app portions of repository guidance.
**Implementation status:** decision truth only; see wiki and validation for current state

## In plain language

Économie is the budgeting product and Intelligence is the personal assistant product. Existing KindBudget, Nova and GenAI source is being consolidated; importing it did not finish integration or authorize combining personal data.

The binding decision follows. See the [product and platform guides](../README.md) for current behavior and limitations.

## Decision

### 1. Consolidation direction is approved

Dutiva Économie is the canonical budgeting product consolidated from KindBudget. Dutiva Intelligence is the canonical personal assistant product formed by consolidating Nova and standalone GenAI. Standalone GenAI should not continue as a separate shipping user-facing assistant product.

### 2. Product intent is not implementation truth

The canonical product direction does not make imported transitional code compliant with the target architecture. `apps/kindbudget`, `apps/nova` and `apps/genai` are exact transitional snapshots unless and until migration evidence says otherwise. Their current implementation state belongs in wiki/current-truth documentation, not in this decision record.

### 3. No expansion of managed-backend dependence

Transitional apps must not expand Firebase/Supabase or other managed-backend dependence. Their temporary patterns must not be copied into core-native products. New consolidation work belongs in the canonical platform repository rather than legacy source repositories.

### 4. Migration must preserve local-first/privacy boundaries

Économie and Intelligence must migrate toward the consolidated architecture: encrypted local structured store, product isolation, exact synchronization where needed, backend-neutral capabilities, deterministic assistant/action authority, bilingual/accessibility behavior and controlled model/provider governance. Migration is adapter-first and evidence-gated rather than a blind rewrite.

### 5. Économie product boundary

Économie is budgeting/personal-finance tooling. It inherits strict money rules: fixed-precision decimal, one conversion path, exact receipts for external effects, calm presentation and no floating-point money. Bank/provider integrations, if any, require explicit plaintext/credential/threat evidence.

### 6. Intelligence product boundary

Intelligence is a personal assistant product, not a wrapper for unmanaged model output. Assistant behavior follows ADR-0047: core-owned rules, explicit execution modes, strict memory provenance/scope/consent/expiry, action ceilings, visible proposals, deterministic enforcement and no cross-product memory by default.

### 7. Consolidation does not create a super-app

Économie and Intelligence remain separate product boundaries. Shared implementation machinery does not merge private finance, assistant memory, credentials or telemetry. Convenience features across products require explicit member-controlled crossing or a future explicit decision.

## Boundaries and non-goals

- No standalone GenAI shipping product.
- No expansion of Firebase/Supabase/managed-backend dependence.
- No copying transitional patterns into core-native apps.
- No merger of Économie/Intelligence private data or authorization boundaries.
- No assumption that consolidation is already implemented.

## Evidence and activation gates

- Migration slices require inventory, adapter boundaries, data migration/rollback evidence, credential isolation evidence and current-vs-target status tracking.
- Économie financial/provider integrations require exact decimal, duplicate-prevention, reconciliation and threat evidence.
- Intelligence assistant migration requires memory/autonomy/credential/provider enforcement evidence.
- Browser/device behavior follows the same automation-first, targeted high-risk physical validation posture as other products.

## Deferred or unresolved items

- Exact Économie and Intelligence feature scope beyond consolidation direction.
- Exact migration order and cutover plan.
- Whether transitional apps are archived, hidden, renamed or maintained temporarily is an operational/product decision outside this record.
- Detailed provider integrations require separate concrete evidence.

## Source disposition

| Source | Use in this record |
|---|---|
| ADR-0042 | Consolidation direction carried forward with explicit transitional-status and architecture-boundary language. |
| Repository guidance | Transitional snapshots and no-expansion constraints preserved as implementation guardrails, not product endorsement. |
