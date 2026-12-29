# Dutiva v0.4 adoption and documentation-impact map

**Date:** 2026-12-29 UTC
**Status:** proposal for founder review. This is not an ADR, does not supersede accepted ADRs and does not modify implementation authority.
**Source repository revision inspected:** `c679c5a8d51cf24ad1c7cae3e4180786e1bc4621`; working tree clean during review.

## Executive conclusion

The repository already has the right documentation *idea*: decisions in `docs/adr/`, current implementation truth in `docs/wiki/`, contracts in `docs/specs/`, plans in `docs/plans/`, evidence in `docs/validation/`, drafts in `docs/drafts/` and backend target material in `docs/backend/`.

The fragmentation risk is real because practice has outgrown that idea: target architecture, migration analysis, old proposals, active plans, operational runbooks and historical implementation notes overlap. The correct cleanup is a **permanent canonical documentation structure** with one living architecture home, strict separation between decision/current/target/plan/evidence/operations material, and deliberate migration or archival of old overlapping documents.

## Inventory findings

Observed documentation scale:

| Area | Markdown files | Main finding |
|---|---:|---|
| `docs/adr/` | 43 including README | Decision index is strong, but several proposed/older ADRs need explicit disposition under v0.4. |
| `docs/wiki/` | 52 | Intended as current implementation truth. Most pages lack explicit freshness metadata even though semantic accuracy is enforced only partially by tooling. |
| `docs/backend/` | 13 | Already separates target/migration material from current backend truth, but it is backend-only and now needs to become part of the broader v0.4 adoption story rather than a competing target package. |
| `docs/specs/` | 8 | Generally disciplined durable contracts with statuses. Best existing model to copy. |
| `docs/plans/` | 8 | Mixed active, draft, implemented-in-part and historical material. Several completed/historical execution details should graduate to validation/archive. |
| `docs/drafts/` | 8 | Contains unresolved legal/privacy and old backend/identity material. These need explicit acceptance, rejection, graduation or archival. |
| `docs/validation/` | 288 | Large evidence corpus. It should remain evidence/history, not become navigation for current truth. |
| `docs/devin/` | 23 | Already separates reusable orientation from archived session briefs. Mostly healthy. |

Important positive finding: `docs/README.md` already defines the correct truth types and lifecycle rules. The cleanup should strengthen and enforce that map rather than invent a contradictory one.

## Recommended documentation organization

### Permanent truth types

Keep these as the permanent separation:

1. **`docs/adr/` — decision truth.** What was decided, amended or superseded. Never implementation proof.
2. **`docs/architecture/` — living target/explanatory architecture.** The canonical explanation of the intended platform architecture across layers, currently v0.4. It links decisions and evidence together but never claims implementation.
3. **`docs/wiki/` — current implementation truth.** What the code does now. Update with code. Do not write aspirations here except clearly labeled gaps.
4. **`docs/specs/` — durable contracts.** Protocols, formats and product contracts with explicit implementation status.
5. **`docs/plans/` — active execution/migration plans only.** Completed or historical implementation detail graduates to validation/archive.
6. **`docs/operations/` — operator procedures.** Runbooks, decommission procedures and other repeatable operational instructions, separated from architecture and plans.
7. **`docs/validation/` — dated evidence.** What was tested, where, when and with what result.
8. **`docs/drafts/` — temporary unreviewed input only.** Every draft needs an expiry/graduation path.
9. **`docs/archive/` — superseded or historical material.** A deliberate archive rather than scattered archive semantics.
10. **`docs/devin/` — reusable session orientation only.** Not architecture truth.

### Permanent architecture home

Create one canonical architecture area:

```text
docs/architecture/
  README.md                 # authority boundary and reading order
  target.md                 # living unified target architecture, currently v0.4
  adoption.md               # adoption/ADR-impact/reconciliation state
  evidence/                 # decision evidence summaries and links, not duplicated raw evidence
  backend/                  # backend target/design detail migrated from docs/backend
```

Rules:

- `docs/architecture/target.md` is the **living** target architecture. It is updated as decisions change; it is not a frozen duplicate of every v0.4 artifact.
- ADRs remain decision truth. If `target.md` and an ADR disagree, the ADR wins and the architecture document is defective.
- Architecture documents may explain target direction and relationships, never current implementation. Current implementation belongs in the wiki.
- v0.4 decision/evidence artifacts are inputs and validation material; the permanent architecture document should distill them rather than copy them wholesale.
- `docs/backend/` should eventually be retired as a mixed top-level area. Target/design material belongs under `docs/architecture/backend/`; executable migration plans belong under `docs/plans/`; operator procedures belong under `docs/operations/`; evidence belongs under `docs/validation/`.

## Documentation cleanup actions

### Immediate cleanup before implementation migration

1. **Create the permanent `docs/architecture/` home** with explicit authority boundaries.
2. **Amend `docs/README.md`** to define the permanent truth types and the retirement path for mixed areas such as `docs/backend/`.
3. **Amend the ADR index** only when actual ADR changes are approved; do not use the index as a second decision record.
4. **Add a documentation-drift check** for required metadata and forbidden mixing of target/current language. The existing `dart run tool/check_docs.dart` remains the mechanical floor.
5. **Do not rewrite wiki pages into target state.** Wiki edits happen only when implementation changes.

### Old-document disposition needed

| Area | Cleanup action |
|---|---|
| Proposed ADRs whose substance is now covered by v0.4/ADR-0040/ADR-0041 | Explicitly accept, amend, supersede or leave product-scoped. Do not leave them ambiguous merely because they are old. Highest priority: ADR-0005 local-first, ADR-0032 browser passkey vault, ADR-0035 sign-in/consolidation. |
| `docs/backend/` target package | Split by truth type: backend target/design material moves under `docs/architecture/backend/`; migration plans move under `docs/plans/`; runbooks move under `docs/operations/`; audits/evidence move or remain under `docs/validation/`. Retire `docs/backend/` as a mixed top-level area after links are updated. |
| `docs/drafts/identity-provider-comparison.md` and ADR-0035 rehearsal | Reconcile against SEC-02 evidence. Graduate useful evidence, archive obsolete provider-specific assumptions. |
| `docs/drafts/library-backend.md` | Likely superseded by ADR-0040/0041, Library specs and pilot package; confirm then mark superseded/archive. |
| Privacy/legal drafts | Either schedule legal/privacy review or clearly retain as unresolved risk inputs. Do not silently treat as architecture evidence. |
| `docs/plans/invest-*` overlapping plans | Identify one active canonical Invest plan; mark others historical/superseded or move completed implementation narrative to validation. |
| Implemented-in-part plans such as `mira-voice`, `mira-avatar`, `invest-tally-local` | Keep only active remaining-work portions in plans; move completion history to validation. |
| `docs/devin/archive/` | Already correctly archived; no action beyond linking from a broader archive policy. |

## v0.4 decision-to-ADR impact map

Legend:

- **Aligned** — existing ADR/spec already supports the decision; no new decision record needed.
- **Formalize** — v0.4 adds architecture direction not yet governed by an ADR/spec.
- **Reconcile** — existing proposal/conflict/open question must be resolved or amended.
- **Migration plan** — decision is directionally aligned but requires staged implementation/evidence before changing authority.

| v0.4 decision | Existing decision/documents | Impact | Required action |
|---|---|---|---|
| FE-01 shared app foundation | ADR-0001, ADR-0008, wiki architecture | Aligned | No ADR change. Keep implementation truth in wiki. |
| FE-02 shared design system | ADR-0017, design-system wiki | Aligned | No ADR change. |
| FE-03 exact work/sync states | sync wiki/specs partial | Formalize | Add/amend UX-sync-state contract or product spec; not a full ADR alone unless behavior becomes binding cross-product architecture. |
| FE-04 bilingual/accessibility | ADR-0038, AGENTS rules | Aligned | No ADR change. Strengthen automated evidence under QA-03. |
| FE-05 separate product apps | ADR-0001, product ADRs | Aligned | No ADR change. |
| BE-01 shared core rules | ADR-0001, ADR-0031 | Aligned | No ADR change. |
| BE-02 few small services | ADR-0040 target direction, current edge-function backend reality | Migration plan | Produce service-consolidation plan; do not rewrite current truth before migration. |
| BE-03 Go default/multi-language exceptions | ADR-0001 backend assumptions, ADR-0040 backend-neutral target | Reconcile/formalize | New ADR or amendment is required before implementation authority changes. Make clear existing TypeScript backends are transitional, not defects requiring immediate rewrite. |
| BE-04 share machinery not data | ADR-0002, ADR-0040 | Aligned | No ADR change. Machinery-sharing templates need implementation standards. |
| BE-05 devices draft/server verdicts | ADR-0040 authority split | Aligned/formalize | Product verdict matrices and contracts must be written before implementation. |
| BE-06 durable receipted background work | ADR-0040/0041 partial, current cron/job reality | Formalize + migration plan | Define one durable job/outbox/receipt model and migration path. |
| DB-01 encrypted SQLite | ADR-0041 | Aligned | No ADR change. |
| DB-02 PostgreSQL only where needed | ADR-0041 decision 6, ADR-0040 | Aligned | No ADR change. Product necessity matrix required. |
| DB-03 portable PostgreSQL hosting | ADR-0040 | Aligned + migration plan | Hosting/deployment plan and evidence needed. |
| DB-04 content/ordering/verdict authority | ADR-0040 decision 7 | Aligned | No ADR change. Fill product matrices. |
| DB-05 ciphertext-or-nothing | ADR-0040 decision 5 | Aligned | No ADR change. Exceptions must be documented per capability. |
| DB-06 exact-operation sync | ADR-0041 decision 4, DLS1 specs | Aligned/formalize | Generalize cross-product protocol requirements and adversarial vectors. |
| DB-07 encrypted object/chunk layer | ADR-0041, Library backup/object specs | Formalize generalization | Decide whether Library-proven object/chunk model becomes platform contract; do not assume automatically. |
| API-01 typed commands/sync plus REST | ADR-0040/0041 partial | Formalize | Create communication/contract standard. |
| API-02 machine-checkable contracts/vectors | existing contract scanners and DLS1 vectors partial | Formalize | Create cross-product contract governance spec and CI mapping. |
| API-03 exact retry/concurrency | ADR-0041, sync/outbox invariants | Aligned/formalize | Extend exact-operation rules to non-sync commands. |
| API-04 compatible evolution/safe errors | scattered implementation practice | Formalize | Create API evolution/error standard. |
| API-05 durable boundaries/narrow realtime | current Wellness realtime exception and job reality | Formalize + migration plan | Define durable-by-default boundary and explicit realtime exception criteria. |
| SEC-01 isolated/accountless first | ADR-0002 accepted, ADR-0035 proposed | Reconcile | Resolve ADR-0035 status and HR/Careers exception scope. Keep central sign-in optional/pairwise only. |
| SEC-02 need-based provider choice | ADR-0035 provider-open question, SEC-02 evidence | Formalize/reconcile | Amend ADR-0035 or add successor ADR recording need-based provider posture and no custom/central cross-product identity. |
| SEC-03 browser/native/passkey/device auth | ADR-0032 proposed, Library pairing spec, ADR-0040 open questions | Reconcile/formalize | Decide ADR-0032 disposition and create authentication-mechanism matrix by product/client. |
| SEC-04 server enforcement plus row protection | existing backend practices, no single architecture ADR identified | Formalize | Create authorization enforcement standard and product permission matrices. |
| SEC-05 proven encryption/hybrid PQ/key lifecycle | ADR-0039, ADR-0041, ADR-0032 partial | Mostly aligned | Reconcile browser key/passkey proposal; otherwise no new PQ decision needed. |
| SEC-06 privacy minimization/threat evidence | ADR-0002, ADR-0040, privacy drafts | Formalize | Create product threat/evidence matrix; graduate or archive legal/privacy drafts. |
| RT-01 ownership per capability | ADR-0040 BYOC/capability separation | Aligned | No ADR change. Capability ownership matrix needed. |
| RT-02 simple ops/objective scale triggers | ADR-0040 portability, current operational rules partial | Formalize | Add operating-model standard with explicit triggers. |
| RT-03 one PostgreSQL-backed job model | current cron/edge reality, Invest retirement analysis | Migration plan/formalize | Define target job architecture and migrate concrete cron jobs evidence-first. |
| RT-04 privacy-preserving observability | no single governing ADR identified | Formalize | Add observability/privacy standard. |
| RT-05 cost/recovery/service targets | backend cost audit and validation evidence partial | Formalize | Add product-specific cost/recovery target matrix; keep cost audit as dated evidence. |
| DEV-01 GitHub canonical/GitLab mirror | current canonical operational state is GitLab with GitHub mirror | Direct operational conflict requiring migration | New source-control ADR/migration plan before changing remotes, CI, mirrors or documentation. Directional approval alone is not execution. |
| DEV-02 scoped CI gates | AGENTS and existing gate scripts already close | Aligned/formalize | Document as accepted delivery architecture if not already sufficiently governed. |
| DEV-03 immutable releases/evidence | existing deploy immutability validation/tooling | Aligned/formalize | Consolidate release provenance requirements. |
| DEV-04 controlled promotion/staged migrations | existing migration contract tooling | Aligned/formalize | Consolidate rollout/migration standard. |
| DEV-05 separate decisions/docs/evidence | `docs/README.md` already states this | Aligned | Cleanup/enforce rather than duplicate. |
| QA-01 automation-first targeted devices | testing wiki/AGENTS partial | Formalize | Add validation policy amendment reflecting founder's automation-first constraint. |
| QA-02 adversarial protocol tests | DLS1 conformance/vector work partial | Formalize | Generalize adversarial sync/protocol requirements. |
| QA-03 experience gates | ADR-0038, design/i18n gates | Aligned/formalize | Define automated evidence matrix and targeted device exceptions. |
| QA-04 deterministic AI control/model-change evaluation | ADR-0018, ADR-0034 | Amend/extend | Add pinned-model, golden-eval, canary/shadow and rollback requirements. |
| QA-05 risk-tiered executable evidence | validation register/system partial | Formalize | Consolidate evidence-tier policy; avoid new manual checklist burden. |

## Highest-priority reconciliation items

1. **DEV-01 GitHub canonical** is the only direct operational inversion. It needs its own migration plan and exact cutover/rollback evidence before any repository operation.
2. **BE-03 Go default** must be formalized carefully so it does not imply rewriting existing TypeScript backends or weakening Rust's core role.
3. **ADR-0035 sign-in/consolidation** is proposed and now intersects with SEC-02. It needs explicit disposition rather than lingering as an unresolved parallel identity architecture.
4. **ADR-0005 local-first** is still marked proposed even though ADR-0040/0041 and v0.4 now carry much of the accepted substance. It should be superseded, accepted in part or deliberately retained with narrowed scope.
5. **ADR-0032 browser passkey vault** remains proposed while SEC-03 now approves appropriate standard browser/native/passkey/device mechanisms. It needs product-specific disposition rather than blanket acceptance.
6. **Current backend target package** must not compete with v0.4. ADR-0040 remains controlling for backend direction, but v0.4 now supplies the broader cross-layer synthesis.

## Recommended adoption sequence

### Phase 0 — permanent documentation structure, no implementation change

- Create `docs/architecture/` as the permanent living architecture home.
- Add the distilled v0.4 target, adoption map and evidence links there.
- Amend `docs/README.md` with the permanent truth types, authority boundaries and retirement path for mixed areas.
- Do not change ADR statuses yet except through explicit founder-approved ADR edits.

### Phase 1 — decision reconciliation

- Draft ADR amendments/new ADRs for the small number of cross-cutting conflicts: source-control canonical direction, server-language default, identity posture, service/job/communication/operations standards, AI model-change control.
- Explicitly disposition ADR-0005, ADR-0032 and ADR-0035.
- Keep product-specific ADRs unchanged unless directly affected.

### Phase 2 — documentation cleanup

- Canonicalize active plans; move completed/historical implementation narrative to validation.
- Resolve drafts by graduation, rejection or archival.
- Split and retire the mixed `docs/backend/` area without erasing its detailed backend migration value: target/design to architecture, executable migration plans to plans, runbooks to operations, evidence to validation.

### Phase 3 — migration planning

Choose first migration slices independently, with evidence gates:

- GitHub-canonical migration plan.
- One real Go control-plane slice validating BE-03.
- Library or another product sync/object-recovery slice.
- Product-specific identity pilot only when a concrete account need exists.

## Anti-fragmentation rules

1. One fact has one home; every other reference links to it.
2. Current truth and target truth never share the same unqualified paragraph.
3. Every target document states whether it is accepted direction, proposed implementation plan or evidence.
4. Completed plans do not remain “active” merely because they are useful history.
5. `docs/architecture/` is permanent and living; version-specific working artifacts graduate into it or into validation/archive rather than accumulating as parallel architecture trees.
6. A cleanup commit must update indexes and links in the same commit; no orphaned documents.
7. Mechanical checks are the floor, not proof of semantic truth.

## Recommended immediate next artifact

Before touching the repository, approve or revise this cleanup model. If approved, the next deliverable should be a **documentation migration plan** with exact file movements, status edits, ADR amendments and validation checks grouped into reviewable commits. It should not yet perform the moves.
