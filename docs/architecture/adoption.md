# Architecture adoption state

**Status:** living adoption/reconciliation state
**Authority:** explanatory status only. It does not prove implementation and does not amend ADRs.

## Current state

The v0.4 unified architecture and the consolidated ADR set ADR-0043 through ADR-0057 are approved decision direction. The documentation migration reorganizes decision truth, architecture explanation, current implementation truth, contracts, plans, operations, evidence, drafts and archive material. ADR-0057 approves the documentation authority-plane and lifecycle architecture, while explicitly deferring physical taxonomy moves. None of this itself migrates product implementation or proves compliance.

## Adoption boundaries

- **Decision truth:** active ADRs in `../adr/`.
- **Current implementation truth:** the wiki in `../wiki/`.
- **Target/explanatory architecture:** this directory.
- **Durable contracts:** `../specs/`.
- **Execution work:** `../plans/`.
- **Operations:** `../operations/`.
- **Evidence:** `../validation/`.
- **Historical inputs:** `../archive/decision-inputs/`.

## Explicitly not adopted by documentation cleanup

- GitHub-canonical source-control migration execution.
- Final public deployment topology after the Vercel coupling review.
- Product implementation migration slices.
- Any expansion of browser, backend, AI, identity or managed-backend capability.
- Any claim that transitional imported applications comply with the target architecture.

## Reconciliation rule

When implementation departs from an active ADR, either the implementation is non-compliant/transitional or the decision must be amended through the ADR process. The wiki must continue to describe what exists now, not what the target says should exist.
