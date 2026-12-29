# ADR-0049 — Wellness product direction

**Status:** accepted
**Date:** 2026-12-29
**Consolidates:** ADR-0007, ADR-0009, ADR-0010, ADR-0011, and Wellness-specific portions of ADR-0012, ADR-0014 and ADR-0016 that are not shared AI mechanics.
**Implementation status:** decision truth only; see wiki and validation for current state

## In plain language

Santé brings personal reflection, community and support together without confusing private information with shared information or exploiting vulnerability.

The binding decision follows. See the [product and platform guides](../README.md) for current behavior and limitations.

## Decision

### 1. Wellness is one therapeutic social product

Wellness combines private reflection, therapeutic support, community and messaging in one product while keeping private and shared faces clearly separated. It is not a general-purpose social network and not merely a chatbot. The product must not use engagement-optimization mechanics that exploit vulnerability.

### 2. Wellness navigation remains structured and predictable

The durable product structure centers on clearly separated places for personal reflection/home, community/circles, messages/listeners and assistant/support interaction. Exact count, names and visual metaphors belong in current product specs because ADR-0010 already amended earlier navigation details. Navigation must remain predictable, bilingual and accessible rather than preserving stale screen history as architecture.

### 3. Social form without addictive hooks

Wellness may use social-feed form where it helps members understand themselves and others, but without follower-count pressure, outrage amplification, infinite engagement loops or compulsive checking mechanics. Ranking and personalization are member-serving and local/private by default.

### 4. Private moments and shared participation remain distinct

Private reflection, check-ins and sensitive moments remain private unless explicitly shared through member-controlled action. Shared/community content must visibly separate what others can see. “Only you” or equivalent privacy state must be unambiguous and bilingual.

### 5. Open signup; safety never gated

Wellness signup is open. Crisis detection, fixed crisis replies, moderation safety behavior and emergency-resource paths are never dependent on invitation, subscription, AI access or cloud availability. Safety behavior happens before model execution and remains deterministic.

### 6. Cloud AI limitation is temporary cost control

Invitation/paid limits on Dutiva-run cloud AI are cost/capacity controls, not permanent product architecture. They require explicit review and removal criteria as device/local capability improves or cost changes. Member-run local or own-model paths remain welcome where supported.

### 7. Mira is the Wellness assistant

Mira's identity, therapeutic boundaries, context access, action limitations and language behavior are product-specific. Shared execution, credential, speech, model, safety and autonomy mechanics come from ADR-0047 rather than being redefined here. Mira must not diagnose, replace professional care or overclaim therapeutic authority.

### 8. Wellness privacy posture

Conversations, check-ins, reflections and sensitive state default to encrypted local vaults. Server/cloud participation must follow ADR-0045 ciphertext-or-nothing and explicit-capability rules. Community/moderation features that require shared state are justified exceptions with minimization, consent, audit and evidence.

## Boundaries and non-goals

- No engagement-maximizing feed.
- No gated safety.
- No cross-product data sharing with HR or other products.
- No automatic server visibility into private reflections.
- No claim of professional medical/therapeutic service unless legally and operationally supported.

## Evidence and activation gates

- Feed/community ranking requires anti-engagement and privacy evidence.
- Safety/crisis behavior requires deterministic automated tests and bilingual wording review.
- Cloud AI activation requires cost, safety and entitlement evidence.
- Social features require threat evidence for harassment, coercion, sensitive disclosure and moderation mistakes.
- Detailed visual/navigation changes are product implementation/spec work, not architecture claims.

## Deferred or unresolved items

- Exact current navigation labels, grove/visual concepts and interaction details must be resolved in product specs rather than treated as durable ADR truth.
- Invite/paid AI removal timing depends on measured cost and device-model evidence.
- Community moderation operational model requires further concrete design before launch claims.

## Source disposition

| Source | Use in this record |
|---|---|
| ADR-0007 | Core one-product therapeutic/social direction carried forward with amendments. |
| ADR-0009 | Social-feed direction absorbed; exact details require current-vs-superseded resolution in product specs. |
| ADR-0010 | Durable navigation commitments extracted; design history archived. |
| ADR-0011 | Open signup/never-gated safety carried forward; AI gate reframed as temporary cost control. |
| ADR-0012, ADR-0014 and ADR-0016 | Wellness-specific AI/speech/model details subordinated to ADR-0047. |
