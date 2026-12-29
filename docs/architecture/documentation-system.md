# Documentation system architecture

**Status:** accepted target architecture; physical migration deferred
**Date:** 2026-12-29
**Authority:** explanatory architecture under [ADR-0057](../adr/0057-documentation-architecture.md). It is not current physical-layout truth and does not move any file by itself.

## Purpose

Dutiva's documentation must scale across multiple products, one shared platform, privacy/security obligations and several AI coding agents without becoming contradictory or provider-dependent. The architecture therefore separates **authority**, **subject**, **lifecycle** and **evidence** instead of treating every directory as an undifferentiated document bucket.

This document explains the target. For the layout that exists now, follow [the documentation map](../README.md); for binding decision truth, follow [ADR-0057](../adr/0057-documentation-architecture.md).

## Authority planes

| Plane | Question answered | Current home | Directional target |
|---|---|---|---|
| Decisions | Why was this decided? | `docs/adr/` | `docs/adr/` |
| Current implementation | What exists now? | `docs/wiki/` | retain unless a non-duplicative successor is proven |
| Target/adoption architecture | How should approved pieces fit together? | `docs/architecture/` | `docs/architecture/` |
| Product requirements | What product-specific direction and constraints apply? | product ADRs, product wiki pages and distributed planning material | `docs/products/` when non-duplicative product documentation justifies it |
| Contracts/specifications | What must behavior/formats satisfy? | `docs/specs/` | `docs/specifications/` |
| Planning | When/how should work land? | `docs/plans/` | `docs/planning/` |
| Quality/evidence | What was verified, where and when? | `docs/validation/` | `docs/quality/` or a validated quality umbrella |
| Operations | How is the system run/recovered? | `docs/operations/` | `docs/operations/` |
| Brand/design | What identity/experience constraints apply? | `docs/brand/`, `docs/design/` | `docs/brand/`, `docs/design/` |
| Privacy/security/compliance | What obligations and controls apply? | currently distributed across ADRs, drafts, architecture and evidence | `docs/privacy/`, `docs/security/`, `docs/compliance/` when substantive content justifies them |
| Research/audits | What exploratory findings or reviews inform decisions? | currently distributed across drafts, review and evidence | `docs/research/`, `docs/audits/` |
| Engineering/agent workflow | How contributors and coding agents work? | root `AGENTS.md`, `backends/README.md`; `docs/devin/` compatibility links | root `AGENTS.md`, `docs/engineering/` |
| Archive | What is retained only for provenance? | `docs/archive/` | `docs/archive/` |

The directional target uses the preferred root names `products`, `specifications`, `engineering`, `security`, `privacy`, `compliance`, `quality`, `planning`, `audits` and `research`. It does not require all of them to exist immediately. Empty or nearly empty taxonomy folders make navigation worse, so creation waits for real content.

## Single-source-of-truth rule

Each concept has one owner:

- ADRs explain why decisions were made.
- Architecture explains how approved decisions fit together.
- The wiki explains current implementation.
- Specifications define required behavior and formats.
- Planning defines sequencing, rollback and dependencies.
- Quality/evidence records prove what was tested or observed.
- Operations explains how approved systems are run.
- Product, privacy, security, compliance, brand and design documents own their subject constraints when separate documents exist.

Other pages link to the owner. If duplication is unavoidable for readability, one copy must be marked generated or derivative and checked mechanically where practical.

## Reading experience

The reader-facing entry point is [Understanding Dutiva](../README.md). It groups the existing authority owners by subject without changing their authority or physical paths. Product and shared-concept pages explain behavior and limitations first; their technical detail follows in the same page or in linked authoritative references. This is one documentation system, not a second audience-specific wiki. See [ADR-0057](../adr/0057-documentation-architecture.md#8-one-documentation-system-written-for-people-first) for the binding decision and [the writing guide](../README.md#writing-and-maintaining-pages) for its practical application.

## Lifecycle model

Lifecycle is metadata, not location. A document may be physically located in its subject area while carrying `draft`, `proposed`, `accepted`, `implemented_in_part`, `production_verified`, `superseded` or `historical` status. A draft privacy note belongs directionally in privacy documentation with draft status, not in a permanent status-named holding pen.

Minimum long-lived metadata:

- status/type using the controlled vocabulary;
- date or last-verified/reviewed context;
- scope/applies-to;
- owner or reviewer where review accountability matters;
- evidence or next-review trigger where reliance depends on it.

The current repository uses bold status lines and evidence HTML metadata blocks. YAML-style front matter is acceptable as a future machine-readable form, but mass conversion is deferred until a checker can enforce it. Do not hand-maintain two conflicting metadata copies.

## Agent documentation model

The root `AGENTS.md` is the binding contract for coding agents and contributors. Directional `docs/engineering/` material should be vendor-independent:

```text
docs/engineering/
├── ai-agents/
│   ├── workflows.md
│   ├── conventions.md
│   └── providers/
│       └── devin.md
├── coding-standards.md
└── contribution-guide.md
```

The exact files are illustrative, not a command to create empty structure. Provider files may contain provider-specific invocation details only. Product rules, architectural rules, validation gates and operational permissions remain in canonical provider-independent documents.

Reusable session orientation now lives in [AGENTS.md](../../AGENTS.md#session-orientation-and-finish-report), and Supabase-specific compatibility conventions live in [the backend reference](../../backends/README.md#supabase-compatibility-backend-conventions). `docs/devin/` retains compatibility links and historical briefs; its archive must not be pasted into new sessions without checking current truth. This content consolidation does not execute the directional physical taxonomy.

## Migration principles

1. **Inventory before movement.** Every file gets a target, a reason to stay, or an archive disposition.
2. **Move by coherent slice.** Do not rewrite the entire tree in one unreviewable operation when a subject area can migrate independently.
3. **Update tooling in the same change.** Link checks, validation indexes, generated review artifacts and documentation-structure contracts must agree with the move.
4. **Protect frozen evidence.** Mechanical link repair is allowed; semantic rewriting of dated evidence is not.
5. **No empty taxonomy.** Directories appear when real content justifies them.
6. **No duplicate authorities.** If two candidate homes exist, choose one and make the other a link, generated view or archive.
7. **Preserve reviewability.** Large mechanical rewrites must be reproducible by checked tooling or small enough to inspect directly.

## Current interpretation of ambiguous areas

- **Wiki:** not redundant while it remains the enforced current-implementation truth layer. Product documentation may later extract product-facing requirements, but must not fork implementation detail.
- **Validation:** already a disciplined evidence root. A broader quality directory should be adopted only if it improves navigation without breaking evidence interpretation or stable links.
- **Drafts:** not a desired permanent root. Existing drafts stay put until distributed to subject homes in a reviewed migration.
- **Review:** generated review output belongs directionally with quality/audit material, not in a standalone ambiguous root.
- **Prototypes:** documentation-support prototypes may remain under `docs/prototypes/`; executable/working prototype code may need a repository-level home in a separate decision.

## Near-term implementation order

When file moves are resumed, the lowest-risk order is:

1. formalize metadata/checker rules and migration tooling;
2. migrate provider-specific agent orientation into engineering/ai-agent structure;
3. distribute active drafts into privacy, research, audits, brand or planning subject homes;
4. relocate generated review artifacts into the chosen quality/audit home;
5. evaluate specifications/planning/validation renames with link-stability evidence;
6. consider product/security/compliance roots only after enough substantive non-duplicative content exists.

This order is guidance, not authorization to skip the evidence gates in ADR-0057.
