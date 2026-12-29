# Backend architecture documentation

**Status:** durable documentation home; ADR-0040 is accepted
(2026-12-26), while the detailed target-architecture and migration documents
remain implementation-planning material rather than production truth or
cutover authorization.

This directory is the long-term home for backend architecture documentation.
It is separate from `backends/`, which holds product backend implementation
source, and from `docs/wiki/Backend.md`, which remains current implementation
truth while the Supabase compatibility backends are deployed.

## Reading order for the target package

1. [ADR-0040: Local-first backends and bring-your-own-cloud](../adr/0040-local-first-bring-your-own-cloud.md) —
   the accepted direction, its consequences, open implementation questions and
   binding rules.
2. [Target architecture](../../architecture/backend/architecture.md) — what the backend is meant to
   become: trust zones, authority split, capabilities, bring-your-own-cloud
   profiles, synchronization contract, product fit and verification shape.
3. [Migration plan](../../plans/supabase-migration.md) — how Dutiva could move from the
   current Supabase compatibility backends to that target without a big-bang
   cutover.
4. [Documentation audit](../../architecture/backend/supabase-migration-audit.md) — which existing ADRs,
   wiki pages, root rules and session briefs must be amended, superseded or
   read differently under the accepted direction.
5. [Phase 0 managed-backend inventory](../../validation/phase0-managed-backend-inventory.md) —
   the initial static capability/verdict inventory and machine-readable object
   ledger for the current compatibility backends.
6. [Library pilot hosted-capability inventory](../../validation/library-pilot-inventory.md) —
   the reviewed Library-specific implementation baseline and object-storage
   boundary for the first pilot.
7. [Library pilot preparation](../../plans/library-pilot.md) — the approved pilot
   direction, scope, evidence requirements and founder decisions that remain
   before endpoint/interactive-sync implementation.
8. [Library object-provider evidence](../../validation/library-provider-evidence.md) — the
   reviewed first-validation provider facts, limitations and required
   disposable evidence shape before a real-account validation decision.
9. [Library `DLB1` backup format](../../specs/library-backup-format.md) — the
   object-only encrypted backup/export contract for the first
   implementation milestone.
9. [Library `DLS1` synchronization protocol](../../specs/library-sync-protocol.md) —
   the proposed backend-neutral interactive-sync extraction and canonical
   vector corpus.
10. [Library `DLP1` portable pairing profile](../../specs/library-portable-pairing.md) —
    the accepted member/device-bound pairing credential binding for the first
    portable self-hosted PostgreSQL endpoint.
11. [Library synchronization endpoint conformance design](../../architecture/backend/library-sync-conformance.md) —
    the initial endpoint-neutral runner/manifest and how complete reference,
    portable and adversarial endpoint evidence must still be proven before
    client integration.
12. [Library synchronization alternatives evaluation](../../validation/library-sync-alternatives.md) —
    why established replication/sync libraries are references rather than
    drop-in replacements for `DLS1`.
13. [Portable Library endpoint](../../../backends/library/portable/README.md) — the
    first backend-neutral endpoint adapter slice, its setup/security boundary
    and current live evidence limits.
14. [Hosted-Supabase decommission matrix](../../operations/supabase-decommission-matrix.json) —
    the machine-checkable per-product readiness truth (state, blockers, cron,
    buckets, runtime bindings); regenerated and drift-checked by
    `tool/backend_compat.py matrix --write` / `check`.
15. [Hosted-Supabase decommission runbook](../../operations/supabase-decommission-runbook.md) —
    the evidence-gated operator procedure for deleting hosted projects,
    including HR's theoretical path and Library's special case.
16. [Invest sweep cron retirement preparation](../../operations/invest-cron-retirement.md) —
    the one live external scheduler dependency on a hosted non-HR project,
    with production evidence and exact retirement steps.
17. [Cost audit 2026-12-28](../../validation/cost-audit-2026-12-28.md) — the read-only audit
    of everything the platform pays or could pay (headline: Vercel Pro at
    $18/month is the only recurring cost), with the zero-cost configuration
    each surface must keep under the cost-as-configuration rule.

## Document boundaries

- `docs/adr/` records decisions. ADR-0040 is the accepted decision record for
  this direction.
- `docs/backend/` holds backend architecture, migration and documentation
  analysis that should remain coherent after the Supabase transition language
  is no longer current.
- `backends/` holds deployed product backend implementation source.
- `docs/wiki/` remains current implementation truth. In particular,
  [Backend](../../wiki/Backend.md) describes the deployed Supabase compatibility
  backends until migration evidence says otherwise.
- `docs/plans/` remains for product feature plans; the Supabase migration plan
  lives here because it is inseparable from the backend target architecture.
- `docs/validation/` holds dated evidence records and implementation history.
- `docs/drafts/` remains for unreviewed working drafts and rehearsals; final
  evidence must graduate to `docs/validation/`. The documentation-system map
  is [docs/README.md](../../README.md).

ADR-0040 was accepted on 2026-12-26. Future amendments or rejection of that
direction must update the ADR status and this package in the same commit. Do
not rewrite current wiki truth into target aspiration before implementation
evidence exists.
