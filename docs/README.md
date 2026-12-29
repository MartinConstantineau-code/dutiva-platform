# Dutiva documentation map

**Status:** current documentation-system guide (2026-12-29)

This is the root map for the repository's documentation. It defines what
each documentation area is for, what may be treated as truth, and when
material must move or be retired.

## Start here

1. [The engineering wiki](wiki/Home.md) — how the platform is actually
   built today.
2. [The ADR index](adr/README.md) — architectural and product decisions,
   with proposal/acceptance status separate from implementation evidence.
3. [The architecture home](architecture/README.md) — living target and
   explanatory architecture, adoption state and decision-evidence navigation.
   It is not current implementation truth or independent decision truth.
4. [Documentation system architecture](architecture/documentation-system.md) —
   the ADR-0057 authority-plane, lifecycle-metadata and deferred taxonomy
   migration model.
5. [The active plans index](plans/README.md) — executable or research plans
   for work not yet complete.
6. [`AGENTS.md`](../AGENTS.md) — binding engineering rules for agents and
   contributors.
7. [`backends/README.md`](../backends/README.md) — current backend source
   ownership, isolation and deployment rules.

## Documentation areas and truth type

| Area | Truth type | Lifecycle rule |
|---|---|---|
| `docs/wiki/` | **Current implementation truth.** It describes the code as it is now. | Update in the same commit as the code. A wrong fact is a defect. Do not use it for aspirations except in clearly labeled status/gap sections. |
| `docs/adr/` | **Decision truth.** ADRs record what the founder decided, proposed, amended or superseded. | Decision status is not implementation status. A departure amends an ADR or adds a new one. |
| `docs/architecture/` | **Target/explanatory architecture and adoption state.** It explains the approved direction without becoming decision or implementation truth. | Keep authority boundaries explicit. Target statements require active ADR support; current-state claims require wiki/evidence support. |
| `docs/operations/` | **Operational procedures and machine-readable operational data.** | Runbooks and matrices state scope, prerequisites and evidence requirements. They are not architecture approval or validation evidence. |
| `docs/archive/` | **Historical/superseded material.** Archived ADRs, decision inputs, completed plans, obsolete drafts and duplicate review material. | Retain for provenance. Never cite as current controlling truth where an active successor exists. |
| `docs/specs/` | **Durable contracts.** Interface, format and product contracts that may be proposed, partially implemented or implemented. | Every spec carries its own status. Do not describe the whole directory as either built or unbuilt. |
| `docs/brand/` | **Product naming and brand truth.** | Treat as binding only to the extent its own decision/date lines say; marketing amendments must stay dated. |
| `docs/design/` | **Visual design exploration and reference assets.** | A draft or image is not product truth until the wiki, spec or ADR adopts it. |
| `docs/prototypes/` | **Exploratory prototypes.** | Prototypes inform decisions; they are not implementation evidence or approved product behavior by themselves. |
| `docs/plans/` | **Active execution plans.** Plans explain how accepted work is intended to land. | Add a status block. Mark completed plans complete and move purely historical execution evidence to `docs/validation/`. |
| `docs/validation/` | **Evidence.** Test runs, deployment records, acceptance matrices, rehearsal results and historical implementation logs. | Evidence is dated and scoped. Local/synthetic evidence is never rewritten as production truth. |
| `docs/drafts/` | **Temporary working drafts.** Unreviewed privacy/legal/marketing/input material and unresolved proposals. | A draft must remain clearly labeled with next-review context. Final evidence and accepted architecture must graduate out of drafts; obsolete drafts move to `docs/archive/drafts/`. ADR-0057 treats status-as-location as transitional, but no file move has happened. |
| `docs/devin/` | **Transitional reusable session orientation.** Current shared rules and scoped conventions. | Do not duplicate canonical rules. Point-in-time task prompts belong in `docs/devin/archive/`; ADR-0057 directionally moves reusable agent guidance to vendor-independent engineering documentation, but no file move has happened. |
| `docs/review/` | **Generated review artifacts.** Reviewer-facing outputs such as the French review list. | Generated files must name their generator and be regenerated rather than hand-edited. |

## Required status vocabulary

Use these truth labels consistently:

- `proposed` — not accepted; no implementation authority by itself.
- `accepted` — decided; implementation and release evidence remain separate.
- `accepted in part` — only the named decisions are binding.
- `implemented_in_part` — implemented in named scoped paths; gaps remain explicit.
- `implemented_local` — implemented and locally/synthetically verified.
- `production_verified` — verified in the production environment named in
  evidence.
- `superseded` — retained for history; named successor controls.
- `historical` — evidence or narrative frozen at its date.
- `active` — current plan or operational document.
- `draft` — unreviewed working material.

Implementation wording must name evidence rather than imply it. In
particular, do not write “live”, “done” or “verified” without saying what
environment and evidence prove it.

## Wiki splitting rule

Large wiki references are split by ownership, not by arbitrary length alone.
A parent page keeps the shared contract, orientation and links; a child page
carries one product, backend surface, synchronization surface or coherent
screen group. Every child page links back to its parent and to
[the wiki home](wiki/Home.md), and the parent links every child. Do not copy
the same rules into both places: the child owns the detail, the parent owns
the shared contract.

## Document-level metadata

Long-lived documents should state near the top:

- **Status/type:** one of the controlled labels above.
- **Date or last verified:** when the statement was true.
- **Applies to:** product, backend, platform or document scope.
- **Owner or reviewer:** where accountability or scheduled review matters.
- **Next review:** for drafts, research, legal/privacy inputs and time-sensitive plans.
- **Evidence:** validation file, test gate or deployment record where one
  exists.

ADR-0057 keeps lifecycle status as document metadata rather than physical
location. YAML-style front matter may be adopted for machine-readable
enforcement in a future checked migration; do not maintain conflicting bold
and front-matter status copies.

ADRs already have their own decision metadata. Do not duplicate full ADR
implementation history into their status line; link validation evidence
instead.

## Validation evidence metadata

New validation records should carry a machine-readable metadata block near
the top:

```text
<!-- evidence-metadata
date: 2026-12-26
environment: local
result: passed
products: invest, wellness
commit: exact-source-commit-or-omit
-->
```

Controlled values are defined by `tool/gen_validation_index.py` and copied
into `docs/validation/register.json`. Keep them narrow:

- `environment`: `production`, `preview`, `local`, `disposable`, `synthetic`,
  `mixed`, or `unspecified`.
- `result`: `passed`, `failed`, `mixed`, `informational`, `superseded`, or
  `see-record`.
- `products`: comma-separated product ids (`hr`, `careers`, `invest`,
  `wellness`, `press`, `ops`, `sentinel`, `library`).

The generator still indexes older records without a block. Their inferred
fields are navigation signals only; they do not upgrade local evidence into
production proof and do not replace reading the record. Backfill an explicit
block when relying on a record for a release, deployment, migration or
architectural decision.

## Freshness and drift rules

- Current-truth pages must not describe backend source as living in separate
  product repositories; deployed backend source is under `backends/`.
- Point-in-time implementation statements must either be updated or moved to
  dated evidence/history.
- A document that becomes wrong because of a merge is updated or marked
  superseded in that merge, not left for a later cleanup.
- For any decision change or consolidation, update the controlling ADR first,
  then reconcile its explanatory summaries, active plans, operator
  prerequisites and agent guidance in the same change. Record completed
  decisions once in active ADRs and link to them; never turn an implementation
  detail, dated audit or remaining evidence gate into another founder decision.
  Preserve archived sources and dated evidence; do not use them to override
  active decisions. Use the [integrated target](architecture/target.md) and
  [backend target](architecture/backend/architecture.md) as entry points,
  not parallel rulebooks.
- Generated indexes and review artifacts must be reproducible or checked by
  a tool.
- `dart run tool/check_docs.dart` is the mechanical floor, not the whole
  documentation standard. It cannot prove semantic truth; reviewers still
  need to check whether statements match code and evidence.
