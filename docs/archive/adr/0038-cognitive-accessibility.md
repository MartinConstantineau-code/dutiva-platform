# ADR-0038: Cognitive accessibility as shared platform behavior [superseded]

**Status:** superseded — retained for history; superseded 2026-12-29; active successor(s): [ADR-0044](../../adr/0044-experience-accessibility.md).
**Date:** 2026-12-11
**Deciders:** Martin Constantineau (founder)
**Applies to:** every Dutiva app, shared Flutter package and product design surface.
**Builds on:** [ADR-0017](0017-one-shared-look.md), especially its shared sensory and access settings; [ADR-0013](0013-invest-steadying.md) for calm financial presentation.

## Context

The apps already had fragments of neurodivergent-friendly design: capped lists, fold-outs, reduced-motion page transitions in Wellness, larger text, reading-friendly type, hidden counts and focus mode. Those pieces were copied unevenly, and several shared behaviors were missing: page motion outside Wellness, sheet and dialog motion, contrast personalization, one scanning primitive set, and a consistent numeric-measure pattern.

The governing accessibility need is broader than a visual impairment checklist. People with ADHD, autism, dyslexia, dyscalculia, anxiety or low cognitive bandwidth benefit from predictable order, stable placement, clear focal points, restrained motion, adjustable contrast, readable spacing, explicit numbers beside visual proportions, plain-language explanations, and financial communication that neither manufactures urgency nor gamifies decisions.

## Decision

1. **Cognitive accessibility is platform behavior, not an app-specific enhancement.** `dutiva_access` owns the shared settings and primitives; `dutiva_design` owns shared motion behavior. Every product uses them rather than copying widget implementations.
2. **High contrast joins the shared device-local settings** as `<app>.high_contrast`. It is never synced. It strengthens text, secondary text, borders and controls inside the product's existing palette and joins the device's own high-contrast request. It does not switch to a separate theme or invert the product.
3. **Reduced motion covers the whole interface.** Page transitions, sheets, dialogs, small fold-out motion and the few implicit control animations simply arrive when the member or the device asks for reduced motion. Native back gestures and interaction behavior remain.
4. **Scanning structure is shared.** Section labels, counted disclosures, capped lists and capped wraps have one implementation. They keep order stable, make expansion explicit, and never use infinite streams or automatic rearrangement as a substitute for organization. Invest's holdings use fixed ticker order; market moves never rearrange them.
5. **Numeric measures are explicit.** A bounded score, percentage or progress measure uses the shared `MeasureBar`: a written label, exact digits, a restrained visual bar and, where needed, a plain-language explanation. Colour and bar length never carry the meaning alone. Indeterminate loading is not a measure.
6. **Financial and health communication stays calm.** Copy describes sequence and state without pressure, artificial urgency, streak coercion, comparison loops or reward theatrics. Direction is carried by words, signs and arrows rather than alarm or reward colours. Legitimate domain terms such as an emergency fund or an operational severity remain permitted.
7. **Existing product-specific behavior remains additive.** Hide counts, focus mode, low stimulation and reading type still mean what each product says they mean. New or touched screens use the shared primitives; broader migration of every legacy bar may proceed incrementally when it reduces duplication without changing product rules.

## Consequences

- `AccessSetting` gains `highContrast`; existing stored preferences remain valid because absent values mean off.
- The shared access panel automatically exposes the new setting in apps using it. Wellness keeps its custom panel but persists and exposes the same key.
- Shared page transitions move into `dutiva_design`, so Wellness's solution becomes every app's behavior. Picker and Cupertino-popup wrappers cover the platform surfaces that do not expose `AnimationStyle`; `motionDuration` covers implicit animations.
- App-specific scan implementations in Invest, HR and Wellness become re-exports over the shared implementation, preserving their local count wording helpers.
- Invest's former biggest-share-first holding order is superseded. Exact shares remain visible, but price changes no longer move rows under the member's finger.
- Product cores, backends, synchronization and authorization boundaries are unchanged.
