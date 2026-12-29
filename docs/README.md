# Understanding Dutiva

**Status:** active documentation-system guide (2026-12-29)

[Lire en français (version de lecture à réviser)](fr/README.md)

`dutiva-platform` is the only maintained repository for Dutiva. Its documentation and code are the current source of record; other Dutiva repositories are retired. Missing public functions must be replaced here or explicitly retired.

Dutiva is a family of apps that share a foundation while keeping their product responsibilities and information boundaries separate. This is the starting point for everyone. You can read the overview of each subject, then follow the technical details when you need them. The documents describe a mix of existing software and future decisions; a feature being described here does not mean it is available to everyone today.

## Dutiva in everyday language

Dutiva is a family of apps for personal life and organizational work. Each app has a specific purpose. They share common foundations so familiar controls and important rules can work consistently on different devices. They are not one combined account or one combined store of personal information. There are eight standalone platform apps and two further product directions described below.

The goal is to let people keep and use their own information, with clear choices about sharing and assistance. Personal products are intended to remain useful without an internet connection; actual offline support depends on the feature. Shared work and some services still need a connection. The [platform guide](wiki/Architecture.md) and [storage decision](adr/0045-local-first-storage-backend.md) explain the distinction between what exists and the approved direction.

## Start here

| What would you like to understand? | Start with |
|---|---|
| What Dutiva is and how the apps fit together | [How Dutiva works](wiki/Architecture.md) |
| What each product does | [Our products](#our-products) |
| Where information lives and how it is protected | [Privacy and security](#privacy-and-security) |
| How assistants work and what they may access | [Artificial intelligence](#artificial-intelligence) |
| How apps look and accommodate different needs | [Design, accessibility and languages](#design-accessibility-and-languages) |
| How Dutiva intends to manage costs | [Costs and availability](#costs-and-availability) |
| What is built, planned or verified | [Roadmap](wiki/Roadmap.md), [active plans](plans/README.md), [validation records](validation/README.md) |

## Privacy and security

Your private information and permissions are separated by product, with the approved Personnel/Carrières account exception. Keeping something, synchronizing it, giving an assistant access and authorizing an action are distinct choices. Encryption on a device does not automatically mean a service cannot read data sent to it. Follow the answers below for the exact rules and exceptions. The approved rules are in the [privacy and identity decision](adr/0046-identity-privacy-security.md) and [AI decision](adr/0047-ai-speech-autonomy.md); they do not establish that every capability has shipped.

| Your question | Where to find the answer |
|---|---|
| Are my accounts connected? | [Product boundaries and the Personnel/Carrières exception](wiki/Carrying-Memories.md#overview) |
| What stays on this device? What happens if I lose it? | [Storage, keys and recovery](wiki/Store-and-Encryption.md#overview), [synchronization](wiki/Sync.md) |
| Can an assistant use my information? | [Memory, permission and encryption](wiki/Memory-and-AI.md#overview) |
| Can an assistant do something for me? | [Assistant action limits](wiki/Core-Assistant-Autonomy.md) |
| Can I send a memory to another app? | [Sharing a memory](wiki/Carrying-Memories.md) |
| Are model downloads shared? | [Public model files](wiki/Memory-and-AI.md#on-the-device) |
| Where does my voice go? | [Speech and its permissions](wiki/Voice.md#where-speech-goes) |
| What is still awaiting privacy or legal review? | [Privacy review inputs and release gates](drafts/README.md#privacy-review-inputs) |

For organization records, account deletion and export, consult the specific product page. An organization member’s access is not the same as ownership of a personal vault. Do not assume that deleting an account removes independent copies, records an organization must retain, or data on an offline device immediately.

## Our products

The eight standalone product apps have their own pages. The [official product names](brand/product-names.md) are French-first in both languages; the earlier names remain in app strings and technical identifiers until a separate migration is approved. These explain the purpose, current scope and limitations before the implementation detail. A missing service configuration, a deliberate preview and a local vault are different things; see [build and test modes](wiki/Testing.md#build-and-test-modes). A documented feature is not necessarily a released feature.

| Product | Purpose |
|---|---|
| [Dutiva Santé](wiki/Wellness-App.md) | Personal wellbeing and community |
| [Dutiva Investissement](wiki/Invest-App.md) | Understanding and recording investments |
| [Dutiva Personnel](wiki/HR-App.md) | Managing people and workplace responsibilities |
| [Dutiva Carrières](wiki/Careers-App.md) | Finding jobs and managing applications |
| [Dutiva Archive](wiki/Library-App.md) | Keeping personal files in a private vault |
| [Dutiva Communication](wiki/Press-App.md) | Communications and media work |
| [Dutiva Gestion](wiki/Ops-App.md) | Organizational operations |
| [Dutiva Contrôle](wiki/Sentinel-App.md) | Security detection and reporting |

[Dutiva Économie and Dutiva Intelligence](wiki/Imported-personal-apps.md) are the approved budgeting and personal assistant products. KindBudget, Nova and standalone GenAI are their imported consolidation inputs, not additional integrated core-native products. Économie has begun underlying local ledger work; see [its current core reference](wiki/Core-Economie.md).

## Artificial intelligence

An assistant can help a person understand information or prepare work. It does not have unlimited access or authority. What it can read and do depends on the product, permissions and the type of action. Some models run on the device; others need a configured service. Read [Memory and AI](wiki/Memory-and-AI.md) for information use, [what assistants can do](wiki/Core-Assistant-Autonomy.md) for action limits and [Mira’s voice](wiki/Voice.md) for speech. Those pages own the exact rules, defaults and available capabilities.

## Design, accessibility and languages

Dutiva aims for familiar controls, clear language and interfaces that make it easier to focus. Its shared design rules cover different screen sizes and accessibility needs. Apps are designed for Canadian English and Canadian French; new translations still require review. The [design guide](wiki/Design-System.md) and [language guide](wiki/Internationalization.md) describe the current implementation and remaining work.

## Costs and availability

The approved direction is to make each product work without unavoidable paid infrastructure. Optional paid services may add convenience or capacity; hardware, internet access and outside services may still cost money. This is an architectural requirement, not a promise that every configuration or feature is available for free today. See [pricing and costs](adr/0048-pricing-cost.md) and each product’s availability and limits above.

A decision means a direction has been approved. Built means the implementation exists in the source. Tested means a particular check was performed. Released or available in a live service requires separate evidence. The [roadmap](wiki/Roadmap.md) explains how to find current work and the [validation register](validation/README.md) records dated checks. None of these labels alone promises that an app is ready for public use.

## Dutiva documentation map

If you are reading to understand Dutiva, you can stop here. The sections below explain how to maintain the same documentation and find exact engineering requirements.

## More technical details

The following links are different kinds of documentation, not different versions for different audiences. A decision records what has been approved; implementation pages explain what is built; evidence records what was actually verified.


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
8. [Operational procedures](operations/README.md) — service operation and retirement requirements.
9. [Review drafts](drafts/README.md) and [historical archive](archive/README.md) — unresolved inputs and superseded material.

### Durable technical contracts

Use these specifications when changing the behavior they govern. Their status lines say which requirements have been implemented. Do not infer a release from the presence of a specification.

- Information and synchronization: [memory records](specs/memory-record.md), [generic record replication](specs/generic-replication.md).
- Archive: [shelf format](specs/shelf-format.md), [backup format](specs/library-backup-format.md), [sync protocol](specs/library-sync-protocol.md), [portable pairing](specs/library-portable-pairing.md).
- Santé: [four places](specs/wellness-four-places.md), [social feed](specs/wellness-social-feed.md).

Use the [official naming reference](brand/product-names.md) for names, and the [generated French review list](review/french.md) for translation review. For other topics, follow the relevant product or shared implementation page.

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
| `docs/plans/` | **Execution plans and supporting references.** Plans explain how accepted work is intended to land. | Use status, review triggers and evidence. The index separates current work from supporting design and delivery notes. Mark completed or superseded plans and link successors; move files only through the migration gates. |
| `docs/validation/` | **Evidence.** Test runs, deployment records, acceptance matrices, rehearsal results and historical implementation logs. | Evidence is dated and scoped. Local/synthetic evidence is never rewritten as production truth. |
| `docs/drafts/` | **Temporary working drafts.** Unreviewed privacy/legal/marketing/input material and unresolved proposals. | A draft must remain clearly labeled with next-review context. Final evidence and accepted architecture must graduate out of drafts; mark obsolete drafts and link successors. Archive relocation requires the migration gates. ADR-0057 treats status-as-location as transitional; no file move has happened. |
| `docs/devin/` | **Compatibility navigation and historical session briefs.** | Reusable guidance is now in [AGENTS.md](../AGENTS.md#session-orientation-and-finish-report) and [backend conventions](../backends/README.md#supabase-compatibility-backend-conventions). Old links and briefs remain; no files moved. |
| `docs/review/` | **Generated review artifacts.** Reviewer-facing outputs such as the French review list. | Generated files must name their generator and be regenerated rather than hand-edited. |

## Writing and maintaining pages

Write so a reader can understand the page without knowing the programming languages, hosting services or internal file names. Describe what happens to a person before describing the implementation. Use the product's own vocabulary and explain specialist terms when they are needed.

For product pages, use this reading order, omitting headings that do not apply: purpose and audience; what you can do; information and choices; assistant behavior; availability and limitations; next steps; more technical details; decisions and verification. Use shared pages for shared rules. The overview is a reading guide to the same page, not a separate requirements document.

For shared concepts, explain the problem, behavior, boundaries and current availability first. Keep exact requirements, implementation paths, tests and evidence in the detailed sections or link to their owner. Use visible headings by default; do not rely on HTML disclosure rendering for essential content or stable anchors. Preserve existing anchors until a checked migration is approved.

Use the controlled status below as the source of truth. Explain it in ordinary words where needed: accepted means decided, not necessarily built; implemented locally means tested in that environment, not verified in production. Never introduce a second independently maintained status. Preserve the product localization rules; derived French reading drafts are not a parallel source of truth.

The [documentation decision](adr/0057-documentation-architecture.md#8-one-documentation-system-written-for-people-first) controls this practice.

### Documentation in English and French

The product's bilingual interface and approved legal wording remain subject to
[the language rules](wiki/Internationalization.md). For documentation prose,
maintain one authoritative source page per topic. When a French reading version
is needed, translate from a named source revision, keeping stable identifiers,
links, limitations, status and consent language intact. Have a Canadian French
reviewer check the translation before publication. Treat translations as derived
reading versions, not separate requirements: when the source changes, flag the
translation as stale until it is reviewed again. Do not introduce a parallel
manually maintained wiki, or translate frozen evidence as though it were the
original. The [French reading version](fr/README.md) and paired product overviews cover
this guide’s reader-facing portion and the eight standalone products plus the
imported product directions. They are internal review drafts, not approved public
copy; exact technical contracts remain in the linked source pages. The
`tool/check_doc_translations.py` check compares SHA-256 fingerprints of the exact
translated source sections and requires paired navigation. It fails on missing
or stale versions. Update the translation in the same change as its source,
then record the new fingerprint with `python3 tool/check_doc_translations.py
--fingerprint docs/wiki/Wellness-App.md` (substitute the actual source path).
Never update a fingerprint without reconciling the translation. A fingerprint
match is not language approval. Do not change the `draft` review status until a
qualified Canadian French reviewer has approved that exact version. This is
repository Markdown navigation, not a public bilingual website or a complete
translation of technical and historical documents.

## Where to update a shared topic

Use this routing guide when behavior changes. The implementation page owns
current behavior; the decision or specification owns the approved rule. A
product page adds only its own behavior, exceptions and evidence, with links
to the shared rule. Do not copy a complete shared explanation into each app.

| Topic | Current behavior | Controlling rule or contract |
|---|---|---|
| Platform structure, native packaging | [Architecture](wiki/Architecture.md) | [Platform surface](adr/0043-platform-public-surface.md), [contributor rules](../AGENTS.md) |
| Storage and recovery | [Store and encryption](wiki/Store-and-Encryption.md) | [Storage decision](adr/0045-local-first-storage-backend.md) |
| Synchronization, background work | [Sync](wiki/Sync.md) | [Replication specification](specs/generic-replication.md), [storage decision](adr/0045-local-first-storage-backend.md) |
| Separate accounts and sharing | [Carrying memories](wiki/Carrying-Memories.md), product pages | [Privacy and identity](adr/0046-identity-privacy-security.md) |
| AI, memory and permissions | [Memory and AI](wiki/Memory-and-AI.md), [assistant autonomy](wiki/Core-Assistant-Autonomy.md) | [AI decision](adr/0047-ai-speech-autonomy.md), [memory record](specs/memory-record.md) |
| Speech | [Mira’s voice](wiki/Voice.md) | [AI and speech decision](adr/0047-ai-speech-autonomy.md) |
| Design, accessibility and languages | [Design system](wiki/Design-System.md), [internationalization](wiki/Internationalization.md) | [Experience decision](adr/0044-experience-accessibility.md) |
| Backend compatibility and migration | [Backend](wiki/Backend.md) | [Backend target](architecture/backend/architecture.md), [migration plan](plans/supabase-migration.md); [ADR-0045](adr/0045-local-first-storage-backend.md) controls |
| Product names | [Naming reference](brand/product-names.md) | That reference’s decision and dated amendments; code identifiers stay unchanged until migration |
| Progress, verification | [Product pages](#our-products), [plans](plans/README.md) | [Dated evidence](validation/README.md); no plan or summary is release proof |

## Documentation change checklist

Use this checklist in the same change as the behavior or decision it describes.
It is the one shared documentation review checklist for contributors and agents.

- [ ] The controlling decision/contract and current implementation page agree with the change, or the departure is explicitly marked transitional.
- [ ] The person-facing explanation states what happens, important limits, choices and availability; technical detail retains exact requirements.
- [ ] Shared rules have one owner. Product pages and plans link to it and contain only their own differences; no stale counts or copied status registers.
- [ ] Approval, implementation, local testing and production verification are distinct; dated evidence supports any claim of verification.
- [ ] Product names, bilingual requirements and exact identifiers follow the existing conventions; privacy/security boundaries are not weakened. For changes to data flows, distinguish device storage, server-readable data, recipients, permission, pending versus confirmed revocation/erasure, and product-specific exceptions. Update affected privacy review inputs without treating them as publication approval.
- [ ] Links, anchors, indexes and generators remain valid; no frozen evidence or generated content is manually rewritten. Paired French reading versions match their source sections and their review status remains accurate.
- [ ] Run the applicable checks below and report anything not verified in the merge request.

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

### Keeping the active reading path small

A document does not become active work simply because it is under `plans/` or `drafts/`. Use its status and role: an executable plan owns remaining tasks; a companion owns exact inputs or design details; a contingent proposal waits for its stated review trigger; a historical record preserves past context. Remove retired or supporting work from the main execution list without removing its links. Keep a single status field at the top; `Next review` names the event that requires reconsideration, not a fictitious review date. A completed decision or design selection does not mean its implementation or release is complete.

If a reusable rule moves to a better existing authority, leave the old heading and URL as a link rather than a second editable rule. Physical moves still require ADR-0057’s migration gates. Never edit frozen evidence or mark unresolved work complete merely to make an index shorter.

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
