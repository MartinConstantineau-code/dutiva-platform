# ADR-0050 — Invest product direction

**Status:** accepted
**Date:** 2026-12-29
**Consolidates:** ADR-0013, ADR-0036, and Invest-specific portions of ADR-0015.
**Implementation status:** decision truth only; see wiki and validation for current state

## In plain language

Investissement should help people understand their investments calmly, without amplifying panic. Tally has limited authority. Internal research calls need careful design and evidence; this decision does not make them generally available.

The binding decision follows. See the [product and platform guides](../README.md) for current behavior and limitations.

## Decision

### 1. Invest is calm informational tooling

Invest helps a holder understand and act deliberately on their own portfolio without panic amplification, compulsive checking or noise. It is informational tooling, not generic investment advice. Product wording must remain precise and must not overstate certainty or protection.

### 2. Steadiness goals are product direction

Invest should reduce panic, present market drops calmly, offer delayed-approval or “sleep on it” patterns where appropriate, reduce unnecessary checking prompts and support reflective decision review. Exact interactions are product-scoped and evidence-driven rather than fixed architecture.

### 3. Tally is the Invest assistant

Tally's scope, tone, context access and action limitations are Invest-specific. Shared execution, model, credential, safety and autonomy mechanics come from ADR-0047. Tally must not bypass deterministic money/action authority or imply personal fiduciary advice beyond the approved product boundary.

### 4. Invest calls are carried forward and must be designed well

The internal-tier direction for explicit buy/add/hold/wait/trim/exit stances is carried forward, with the founder's qualifier that it must be designed well. That means strong evidence, auditability, careful product/legal boundaries, model-change control, rollback discipline and clear presentation of uncertainty. Internal-tier status does not eliminate risk.

### 5. Calls require evidence and auditability

Every stance/call must carry supporting evidence, assumptions, time horizon, entry/exit plan where applicable, position-sizing or risk framing where applicable, generated-at/source information and a track-record/audit trail. Users must be able to distinguish evidence-backed analysis from model-generated text and from deterministic server verdicts.

### 6. Money and action authority remain strict

Money is fixed-precision decimal, never floating point. Any trade/order/external effect follows ADR-0047 autonomy ceilings, exact operation/retry rules and server verdict authority where applicable. Model output never directly executes or records financial authority.

### 7. Privacy/local-first posture

Portfolio/holding data remains product-isolated and encrypted locally where personal. Server visibility of plaintext portfolio or watchlist data requires explicit capability justification under ADR-0045. Market data may be server/provider-mediated without implying ownership of private user content.

## Boundaries and non-goals

- No claims of guaranteed returns or protection from loss.
- No autonomous trading by default.
- No panic/engagement optimization.
- No cross-product use of Wellness or other personal data.
- No expansion of internal-tier calls into public advice without explicit legal/product review.

## Evidence and activation gates

- Invest calls require evaluation methodology, backtesting or validation design, audit logs, model/version pinning, rollback evidence and legal/product-boundary review before implementation claims.
- Calm-drop/delayed-approval interactions require accessibility and behavioral evidence, not only visual design.
- Any execution integration requires duplicate-prevention, exact receipt, revocation/cancel and reconciliation evidence.
- Market-data/provider failures must have safe degraded behavior.

## Deferred or unresolved items

- Exact legal/compliance wording and jurisdictional boundaries.
- Exact call-generation methodology, evaluation dataset, human review/internal-use process and rollout gates.
- Exact steadiness interaction details.

## Source disposition

| Source | Use in this record |
|---|---|
| ADR-0013 | Steadiness goals carried forward; interaction details evidence-driven. |
| ADR-0015 | Invest-specific Tally behavior retained; execution mechanics moved to ADR-0047. |
| ADR-0036 | Invest calls carried forward unchanged as direction, qualified by strong evidence/auditability/legal boundaries. |
