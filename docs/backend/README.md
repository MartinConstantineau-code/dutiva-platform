# Backend architecture documentation

**Status:** durable documentation home; the initial target/migration package
is proposed for founder review (2026-12-26). At this stage nothing here is
accepted architecture, production truth or implementation authorization by
itself.

This directory is the long-term home for backend architecture documentation.
It is separate from `backends/`, which holds product backend implementation
source, and from `docs/wiki/Backend.md`, which remains current implementation
truth while the Supabase compatibility backends are deployed.

## Reading order for the current proposal

1. [ADR-0040: Local-first backends and bring-your-own-cloud](../adr/0040-local-first-bring-your-own-cloud.md) —
   the decision being proposed, its consequences, open questions and the rules
   that become binding only if accepted.
2. [Target architecture](architecture.md) — what the backend is meant to
   become: trust zones, authority split, capabilities, bring-your-own-cloud
   profiles, synchronization contract, product fit and verification shape.
3. [Migration plan](supabase-migration.md) — how Dutiva could move from the
   current Supabase compatibility backends to that target without a big-bang
   cutover.
4. [Documentation audit](supabase-migration-audit.md) — which existing ADRs,
   wiki pages, root rules and session briefs must be amended, superseded or
   read differently if the direction is accepted.

## Document boundaries

- `docs/adr/` records decisions. ADR-0040 is the decision record for this
  proposal.
- `docs/backend/` holds backend architecture, migration and documentation
  analysis that should remain coherent after the Supabase transition language
  is no longer current.
- `backends/` holds deployed product backend implementation source.
- `docs/wiki/` remains current implementation truth. In particular,
  [Backend](../wiki/Backend.md) describes the deployed Supabase compatibility
  backends until migration evidence says otherwise.
- `docs/plans/` remains for product feature plans; the Supabase migration plan
  lives here because it is inseparable from the architecture proposal.
- `docs/validation/` holds dated evidence records and implementation history.
- `docs/drafts/` remains for unreviewed working drafts and rehearsals; final
  evidence must graduate to `docs/validation/`. The documentation-system map
  is [docs/README.md](../README.md).

When the founder accepts, amends or rejects ADR-0040, update the ADR status and
this package in the same commit. Do not rewrite current wiki truth into target
aspiration before implementation evidence exists.
