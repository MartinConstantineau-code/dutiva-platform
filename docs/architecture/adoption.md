# Architecture adoption state

**Status:** active adoption/reconciliation state
**Authority:** explanatory status only. It does not prove implementation and does not amend ADRs.

This page explains which architectural decisions have been approved and which changes still need to be carried out. Approval alone does not prove that a product has changed.

## More technical details

## Current state

The v0.4 unified architecture and the consolidated ADR set ADR-0043 through ADR-0057 are approved decision direction. The documentation migration reorganizes decision truth, architecture explanation, current implementation truth, contracts, plans, operations, evidence, drafts and archive material. ADR-0057 approves the documentation authority-plane and lifecycle architecture, while explicitly deferring physical taxonomy moves. The plain-language approach accepted in ADR-0057 is implemented in the main documentation and wiki introductions; reusable agent guidance has been consolidated into the root contract and backend reference. Physical taxonomy changes and machine-readable lifecycle enforcement remain deferred. None of this itself migrates product implementation or proves compliance.

## Adoption boundaries

Use [the documentation map](../README.md#documentation-areas-and-truth-type)
for the authoritative current locations. This page owns adoption and
reconciliation status only, not another directory taxonomy.

## Explicitly not adopted by documentation cleanup

- GitHub-canonical source-control migration execution.
- Final public deployment topology after the Vercel coupling review.
- Product implementation migration slices.
- Any expansion of browser, backend, AI, identity or managed-backend capability.
- Any claim that transitional imported applications comply with the target architecture.

## Reconciliation rule

When implementation departs from an active ADR, either the implementation is non-compliant/transitional or the decision must be amended through the ADR process. The wiki must continue to describe what exists now, not what the target says should exist.
