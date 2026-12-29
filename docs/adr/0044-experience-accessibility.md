# ADR-0044 — Experience, design system, accessibility and bilingual behavior

**Status:** accepted
**Date:** 2026-12-29
**Consolidates:** ADR-0017, ADR-0038, and relevant interface portions of ADR-0001.
**Implementation status:** decision truth only; see wiki and validation for current state

## In plain language

The apps should feel related, work on different devices, offer light and dark themes, and be accessible in Canadian English and French with the same meaning. These are requirements, not proof that every screen meets them today.

The binding decision follows. See the [product and platform guides](../README.md) for current behavior and limitations.

## Decision

### 1. One token-driven design system

Dutiva uses one shared semantic design system across products. Colors, typography, spacing, radii, shape, motion and component foundations come from design tokens, not literals. Generated outputs feed Flutter, web and native surfaces rather than hand-copied values. Product-specific additions must be narrow, documented and still token-driven.

### 2. Light and dark themes are first-class

Both themes are designed and validated. Status colors use semantic roles rather than hard-coded hue choices. A feature is not complete if it only works visually in one theme.

### 3. Native and adaptive behavior

Every screen is adaptive across phone, tablet, resizable desktop/browser windows and keyboard/mouse/trackpad input. Mobile form factors come first. Navigation, controls, gestures, motion, shape and typography follow platform expectations while sharing the Dutiva visual foundation. Touch is never assumed.

### 4. Bilingual everything

Every user-facing string is an English/French pair from the start. EN and FR carry the same meaning and hedge strength. Product vocabulary is governed rather than improvised. Generated native string catalogues derive from the shared source; no hand-copied divergence. Privacy, safety and localness claims must not differ in meaning between languages.

### 5. Cognitive accessibility is product behavior

Accessibility includes visual, motor, cognitive and emotional load. Shared behavior includes:

- text contrast at least 4.5:1 and control-border contrast at least 3:1 in both themes;
- reduced-motion handling;
- predictable scanning structure and consistent navigation;
- explicit numeric or textual measures rather than color-only meaning;
- calm presentation of financial, health, safety and security information;
- plain-language explanations for risk, failure, waiting and irreversible actions;
- no dark patterns or engagement hooks.

### 6. Exact work and sync states

Interfaces explain meaningful work/sync state — for example local-only, queued, syncing, waiting for verdict, conflict, failed, recoverable or cloud-disabled — rather than hiding behind a vague online/offline badge. Safety behavior must not depend on network or model availability.

### 7. Product calmness is shared platform posture

Products avoid compulsive checking, fear amplification, engagement optimization and needless notification pressure. Exact product interactions remain product-scoped, but the calm and cognitively accessible posture is shared.

## Boundaries and non-goals

- No emoji in UI, copy or product strings.
- No visual redesign merely for stylistic novelty.
- No claims of platform-native behavior without device/browser evidence.
- No use of accessibility language as marketing when measures are unimplemented or unverified.
- No requirement that every product look identical; shared foundations do not erase product-appropriate tone.

## Evidence and activation gates

- Automated bilingual, accessibility, adaptive-layout and design gates run by default.
- Targeted physical-device or real-browser review is required for high-risk input, navigation, storage, speech, financial or safety behavior.
- New visual/status vocabulary must include EN/FR wording review.
- High-contrast/reduced-motion and keyboard/mouse behavior require repeatable checks, not one-off screenshots.

## Deferred or unresolved items

- Exact per-product calm-interaction details are product decisions and evidence-driven.
- Physical-device coverage remains targeted rather than a universal pre-deployment gate.
- Public marketing/editorial wording is documentation/content governance, not architecture truth.

## Source disposition

| Source | Use in this record |
|---|---|
| ADR-0017 | Shared token-driven design system carried forward substantially intact; implementation narrative pruned. |
| ADR-0038 | Cognitive accessibility carried forward substantially intact. |
| ADR-0001 | Interface/adaptive/native/bilingual commitments integrated here rather than duplicated in the platform constitution. |
