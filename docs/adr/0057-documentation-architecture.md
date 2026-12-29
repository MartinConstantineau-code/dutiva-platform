# ADR-0057 — Documentation architecture and lifecycle

**Status:** accepted
**Date:** 2026-12-29
**Consolidates:** documentation-system guidance in `docs/README.md`, the documentation migration cleanup rules, and the founder-supplied documentation-structure assessment of 2026-12-29.
**Implementation status:** decision truth only; the physical documentation layout does not change in this record

## In plain language

Dutiva has one documentation system for everyone. Start by explaining what a person needs to understand, then give the exact rules and technical details. Decisions, current behavior, plans and dated tests answer different questions. Keep each rule in one maintained place, preserve historical evidence and update the relevant explanation when the software changes. This decision approves the writing and organization approach, not a new set of product features or a physical file move.

Start with [Understanding Dutiva](../README.md); the binding documentation rules follow.

## Decision

### 1. Documentation is platform infrastructure

Documentation is part of the Dutiva platform, not an optional narrative around it. A code, backend, protocol, operational or product-rule change must keep its controlling documentation truthful in the same change. A wrong current-truth statement is a defect. Documentation work should optimize for correctness, predictable authorship, reviewability and long-term maintenance by a solo developer working with multiple AI coding agents, not for document count.

### 2. Authority is separated by truth type

Every important concept has one authoritative home. Other documents link to it rather than copying its substance.

| Truth type | Authoritative purpose |
|---|---|
| Decision truth | Why a decision was made, its scope, status and explicit exclusions. Active ADRs control. |
| Current implementation truth | How the repository, products, backends and clients actually work now. The wiki controls unless a future migration names a successor. |
| Target/explanatory architecture | How approved decisions fit together and what adoption state they are in. It does not claim implementation. |
| Contract/requirements truth | What interfaces, formats, protocols and product behavior must satisfy. |
| Planning truth | How accepted or research work is intended to land, including sequencing and rollback gates. |
| Quality/evidence truth | Dated validation, test, review, audit and production evidence. Evidence never becomes stronger than its environment and result. |
| Operational truth | How approved systems are deployed, run, recovered and maintained. |
| Product/domain truth | Product-specific requirements, privacy, security, compliance, brand and design constraints where separate documents are justified. |
| Research/assessment truth | Exploratory studies, audits, findings and unresolved inputs, clearly marked as non-authoritative until adopted. |
| Historical truth | Superseded or obsolete material retained for provenance. |

A document may link across truth types, but it must not silently merge them. In particular, target architecture is not current implementation truth, plans are not evidence, drafts/research are not approval, and evidence is not a standing authorization.

### 3. Lifecycle status is metadata, not a document's subject

Document status must be explicit metadata near the top of the document or in a machine-readable metadata block. Status, owner or reviewer, scope, date/last-review context and evidence links are lifecycle facts. They must not be inferred primarily from whether a file sits in a status-named directory.

The existing controlled labels remain: `proposed`, `accepted`, `accepted in part`, `implemented_in_part`, `implemented_local`, `production_verified`, `superseded`, `historical`, `active` and `draft`. New long-lived documentation should use those labels consistently. Exact machine-readable front-matter enforcement is deferred until a checker exists; the current bold-status and evidence-metadata conventions remain valid transitional forms.

`docs/drafts/` is therefore transitional rather than a desired permanent taxonomy. Its content should eventually live in subject-matter homes such as privacy, research, audits, brand or planning while retaining explicit draft status. Until those moves are separately executed, existing links and locations remain stable.

### 4. Agent guidance is vendor-independent

Dutiva's institutional engineering knowledge must not be organized around one AI coding provider. The root `AGENTS.md` remains the binding agent/contributor contract. Reusable agent workflows, conventions and provider-specific notes belong directionally under a future `docs/engineering/ai-agents/` area, with provider-specific material isolated beneath it. `docs/devin/` is transitional orientation material, not the permanent owner of platform rules.

No provider-specific document may duplicate or override `AGENTS.md`, active ADRs, the wiki, backend ownership rules or validation evidence. A future migration may rename or redistribute `docs/devin/` only with link and archive preservation.

### 5. Target taxonomy is directional, not yet physically executed

The preferred long-term taxonomy is:

```text
docs/
├── adr/
├── architecture/
├── products/
├── specifications/
├── engineering/
├── design/
├── brand/
├── security/
├── privacy/
├── compliance/
├── operations/
├── quality/
├── planning/
├── audits/
├── research/
└── archive/
```

This is a directional target, not a command to create empty directories. Create or rename a directory only when enough substantive documentation exists to justify it and a reviewed migration updates links, indexes and tooling in the same change.

The current physical roots remain authoritative until then. In particular:

- `docs/wiki/` remains current implementation truth and is not automatically redundant merely because product or architecture documentation exists;
- `docs/validation/` remains the dated evidence home unless a quality migration proves a safer umbrella structure;
- `docs/specs/` and `docs/plans/` remain stable current paths even though `specifications` and `planning` are the preferred long-term names;
- `docs/prototypes/` remains the home for documentation-support prototypes until a separate decision determines whether working prototypes belong outside `docs/`.

### 6. Stable links and evidence integrity outrank cosmetic tidiness

Documentation moves must preserve inbound meaning. Dated evidence, acceptance matrices, validation records and archived decision inputs are historical evidence: migration tooling may repair links mechanically, but must not rewrite claims, dates, results, visible source anchors or evidence scope. A move that cannot preserve generated indexes, heading anchors and evidence interpretation is not ready.

External links and merged-MR references are not guaranteed redirect behavior merely because Git detects a rename. Large moves therefore require an explicit inventory, rewrite map, checker updates and post-move audit.

### 7. Repository-level documentation has a distinct role

Repository-wide contributor and security orientation belongs at the repository root when Git hosts and contributors expect it there: `AGENTS.md`, `README.md`, and future `CONTRIBUTING.md`, `SECURITY.md`, `LICENSE` or `CHANGELOG.md` where justified. Root files summarize and link; they do not duplicate detailed product, architecture or operational truth.

### 8. One documentation system, written for people first

**Amendment accepted:** 2026-12-29 (founder approval of the plain-language-first documentation approach).

The default reading experience must explain Dutiva in plain language, without requiring engineering knowledge. The same documentation serves the founder, other non-technical readers, engineers and AI agents. Do not create parallel technical and non-technical sources of truth.

- Organize navigation around the reader's questions and subjects, independently of the physical directory layout.
- Start long-lived explanatory and product pages with purpose, intended reader, behavior, available capabilities, important limits and what is not yet built, as applicable. Explain necessary specialist terms at first use. Use short paragraphs and descriptive links.
- Add progressively deeper sections for business rules, privacy boundaries, exceptions and implementation. Use a visible `More technical details` heading, with links to the authoritative contract, decision or evidence where appropriate. Short optional detail may use collapsible Markdown only after renderer and checker compatibility is verified; essential limitations must never be hidden.
- Keep exact requirements, security boundaries, interface contracts, tests and evidence intact. A plain-language explanation must not expand permissions, weaken safeguards or turn a decision, local test or plan into a release claim.
- Maintain a consistent vocabulary across products. Keep controlled lifecycle metadata as the single machine-readable status; use a plain-language explanation of its meaning, not a second independent status field.
- Update the accessible explanation and affected technical detail in the same change. Summaries orient; they do not override the authoritative owner or reproduce independent requirements.
- Technical reference, operational procedures and agent instructions remain precise; frozen evidence, archived material and generated content retain their existing integrity and generation rules. Plain language does not authorize public disclosure.

The migration is incremental: update the main entry points and existing authoritative pages first, preserve paths and anchors, and apply the existing migration gates before any physical reorganization.

## Boundaries and non-goals

- This record does not move, rename or delete any existing documentation file.
- This record does not create empty target directories.
- This record does not authorize rewriting frozen validation evidence or historical decision inputs.
- This record does not make draft privacy/legal/marketing/research material approved guidance.
- This record does not require more documentation; it requires clearer authority and lifecycle for necessary documentation.
- This record does not make any AI provider's workflow canonical for Dutiva.

## Evidence and migration gates

Before any physical documentation migration is considered complete, its merge request must include:

1. an exact source-to-target file inventory and rationale for any document that does not move;
2. link, heading-anchor, generated-index and documentation-checker updates in the same change;
3. a frozen-evidence audit proving claims, dates, outcomes and visible acceptance anchors were not strengthened or rewritten;
4. regeneration or deliberate non-regeneration of affected indexes with the reason recorded;
5. validation that no product code behavior changed unintentionally;
6. current-truth documentation updated in the same commit or merge request;
7. GitLab/GitHub synchronization after merge.

## Deferred or unresolved items

- Exact sequencing and naming of the future physical migration, including whether `docs/validation/` remains the evidence root or becomes part of a broader quality area.
- Whether product documentation should be extracted from wiki pages into a separate `docs/products/` tree without duplicating current implementation truth.
- Exact machine-readable front-matter schema and checker enforcement.
- Final disposition of `docs/prototypes/` and generated French review artifacts.
- Whether and when to add root `CONTRIBUTING.md`, `SECURITY.md`, `LICENSE` or `CHANGELOG.md` files.
- Detailed content owners/review cadences beyond the founder's ultimate authority.

## Source disposition

| Source | Use in this record |
|---|---|
| Founder-supplied documentation-structure assessment, 2026-12-29 | Target taxonomy, vendor-independent agent documentation, metadata-not-location lifecycle, single-source-of-truth and root-file recommendations carried forward directionally. |
| `docs/README.md` after the 2026-12-29 documentation migration | Existing truth-type separation, controlled status labels, evidence-metadata rules and freshness requirements consolidated. |
| `docs/validation/documentation-migration-cleanup.md` | Evidence-integrity, relocation-audit and pre-existing-drift constraints carried forward. |
| `AGENTS.md` | Repository-wide binding-agent role preserved. |
