# Supabase migration documentation audit

**Status:** historical pre-consolidation assessment; not an active task list (2026-12-29)
**Package:** [Backend architecture index](README.md)
**Decision record:** [ADR-0045](../../adr/0045-local-first-storage-backend.md) (successor to archived ADR-0040)
**Target architecture:** [backend target architecture](architecture.md)
**Migration plan:** [Supabase migration plan](../../plans/supabase-migration.md)

## Contents

- [1. Audit method](#1-audit-method)
- [2. Highest-impact contradictions](#2-highest-impact-contradictions)
- [3. ADR-by-ADR impact](#3-adr-by-adr-impact)
- [4. Wiki impact](#4-wiki-impact)
- [5. Root rules and session-brief impact](#5-root-rules-and-session-brief-impact)
- [6. Documentation defects found during the audit](#6-documentation-defects-found-during-the-audit)
- [7. Recommended documentation sequence](#7-recommended-documentation-sequence)
- [8. What should not change](#8-what-should-not-change)

This audit preserves the original diagnosis and recommendations from before
the active ADR consolidation. Its references to ADR-0001 through ADR-0040
are historical, not instructions to revise archived records. Its proposed
documentation sequence in section 7 has been superseded by consolidation
into the active ADR set; do not reopen it. For current decisions read
[ADR-0045](../../adr/0045-local-first-storage-backend.md),
[ADR-0046](../../adr/0046-identity-privacy-security.md),
[ADR-0048](../../adr/0048-pricing-cost.md) and
[ADR-0055](../../adr/0055-library.md); for active work use the linked migration
and Library pilot plans. The [backend wiki](../../wiki/Backend.md) remains
current implementation truth. The audit below is retained for provenance.

## 1. Audit method

Reviewed:

- every ADR-0001 through ADR-0039 decision record (now physically archived);
- the engineering wiki pages that describe backend, architecture, sync,
  storage, memory/AI and product apps;
- root contributor/agent rules and Devin session briefs that tell future
  sessions how backends are shaped.

Impact labels:

- **Supersede:** the document names a backend shape that should no longer be
  the target.
- **Amend:** the principles mostly survive, but backend-specific assumptions
  or wording must change.
- **Interpret:** the document can remain if read through ADR-0040's split of
  content, ordering and verdict authority.
- **No direct change:** not materially affected by the backend move.

## 2. Highest-impact contradictions

1. **ADR-0001 makes an isolated Supabase project the default backend boundary.**
   ADR-0040 makes backend capabilities portable and treats Supabase as one
   adapter. This is the central amendment.
2. **The current backend wiki is implementation truth, not target truth.**
   It correctly documents the deployed Supabase backend, but must be clearly
   labeled current/compatibility architecture once migration starts.
3. **`docs/wiki/Architecture.md` was already stale about backend source
   location.** Before this package it said backends were not in this
   repository and stayed in product repos, while the root README and backend
   wiki correctly say `backends/` is now the deployed backend source of truth.
   This was a present-tense defect independent of the post-Supabase proposal,
   and is corrected here.
4. **ADR-0012's own-server shape is explicitly Supabase-shaped.**
   The broader member-controlled-server principle aligns with the new
   direction, but the implementation requirement — a member-run Supabase
   project with Wellness's schema — should become one legacy/profile-specific
   adapter, not the target protocol.
5. **The pricing/entitlement model assumes server-decided allowances and
   managed infrastructure.** Device and own-cloud use remain free, but the
   exact entitlement authority must be redesigned when the data plane is
   member-controlled.
6. **ADR-0035 evaluates central identity partly through Supabase auth/OIDC.**
   Moving away from Supabase forces a wider question: whether central Dutiva
   identity is still needed at all, or whether product-local/member-controlled
   identity is the long-term default.
7. **Business products cannot be migrated as simple encrypted personal sync.**
   HR, Careers, Press, Ops and Sentinel have organization, employee,
   compliance, security and audit requirements. Their control-plane authority
   needs separate product decisions before implementation.

## 3. ADR-by-ADR impact

| ADR | Impact | Required treatment under post-Supabase direction |
|---|---|---|
| 0001 Native platform | **Amend** | Replace “isolated Supabase project is the default boundary” with backend-neutral capability isolation. Keep Rust core, thin clients, server verdict authority, product isolation and governed inference. Clarify content/ordering/verdict authority. |
| 0002 Identity and cross-domain memory | **Amend** | Privacy and isolation principles remain binding. Remove or contextualize assumptions that each identity lives in that product's Supabase project; restate them as product-local/member-controlled/managed identity profiles. |
| 0003 Voice processing | **Amend** | Confirm server voice processing is optional capability infrastructure, not an implicit Supabase dependency. Device/private-member-provider rules remain aligned. |
| 0004 Voice sources | **Amend** | Server voice source becomes one hosted capability adapter; local voice and captions remain primary offline behavior. |
| 0005 Local-first | **Amend** | Direction strongly aligns. Broaden “server” away from Supabase/managed chain; reconcile Canadian managed inference proposal with member-owned inference and managed free-tier limits. |
| 0006 Who pays | **Amend** | Keep “free on device; safety never metered.” Redesign server entitlement, allowance, billing verification and cost ceilings for member-owned data planes and constrained managed services. |
| 0007 Wellness social-first | **Amend** | Community/listener/moderation features are inherently multi-user. Separate private local wellness records from shared social state and decide which control plane owns the latter. |
| 0008 Web apps | **Interpret** | Browser parity and vault rules survive. Update backend configuration/deployment assumptions as runtime/backend adapters change. |
| 0009 Wellness feels social | **Amend** | Feed pools, follows, notes and reports are shared-state capabilities, not private sync. Identify them as managed/federated coordination dependencies. |
| 0010 Wellness home grove | **No direct change** | Product presentation decision; backend impact only through the data it displays. |
| 0011 Wellness open signup AI invite | **Amend** | Sign-up and cloud-AI invitation currently assume a managed auth/entitlement backend. Decide what is accountless, what requires product identity, and how invitations work under constrained managed infrastructure. |
| 0012 Wellness own model/storage | **Supersede implementation; keep principles** | Member-controlled models and storage are aligned. Replace member-run Supabase-project requirement with backend-neutral sync endpoint profiles; treat Supabase self-hosting as a legacy/possible adapter only. |
| 0013 Invest steadying | **Interpret** | Mostly product behavior. Determine whether steadying data is private local data or shared/verdict data. |
| 0014 Wellness own voice | **Interpret** | Strongly aligned: member-owned speech provider credentials stay vault-only. No Supabase assumption except surrounding sync/account behavior. |
| 0015 Invest own/device models | **Interpret** | Strongly aligned; no fundamental change. Clarify that own inference does not require Dutiva backend availability. |
| 0016 Wellness mind on phone | **No direct change** | Device model direction aligned. Update only obsolete server/relay assumptions where present. |
| 0017 Shared look | **No direct change** | Explicitly says shared look is not shared infrastructure; unaffected. |
| 0018 One AI pattern | **Amend** | `device` and `own` align. `dutiva` must be described as an optional managed capability, not a default backend dependency. Hosted AI off remains unchanged. |
| 0019 HR/Press/Ops/Sentinel native | **Amend** | Supabase-project-per-product launch assumptions need replacement with backend-neutral product backend/control-plane requirements. |
| 0020 HR native workspace | **Amend** | HR keeping its Supabase project is no longer target architecture. Needs organization/managed control-plane decision, employee-data analysis and migration plan. |
| 0021 HR Advisor AI | **Amend** | Ellis's `dutiva` route depends on a managed AI/control-plane capability. Device/own routes align; server authority and context minimization remain. |
| 0022 Press native | **Amend** | “Own Supabase project” becomes own isolated backend/control-plane capability. Public newsroom distribution and shared editorial workflow need separate treatment. |
| 0023 Ops native | **Amend** | Same as Press, with stronger verdict/audit implications for finance/governance records. |
| 0024 Sentinel native | **Amend** | Same as Press/Ops plus security evidence, probe authority and scan abuse prevention. |
| 0025 One marketing site | **No direct change** | Static marketing architecture remains compatible and may become more important as public distribution separates from private backends. |
| 0026 Careers native app | **Amend** | HR/Careers shared Supabase project/account exception must be re-decided in control-plane terms. Candidate-private data and employer-facing workflow should be separated. |
| 0027 App subdomains/deployment | **Amend** | Deployment docs assume compile-time Supabase URL/anon key and live backends. Target needs runtime/backend profile configuration and explicit testing-build semantics. |
| 0028 Library native app | **Amend** | Already closest to target. Keep E2EE, own S3, no-sharing, recovery principles. Treat hosted Supabase/B2 arrangement as optional managed compatibility profile; resolve transactional ordering honestly. |
| 0029 Shelf compression/dedup | **Interpret** | Mostly encryption/storage format. Backend accounting and object cleanup must remain adapter-neutral. |
| 0030 Shared model store | **Interpret** | Public model distribution is compatible. Ensure models.dutiva.ca/public asset distribution is not coupled to private backend databases. |
| 0031 Per-product cores | **Interpret** | Product facades remain useful and become more important. No Supabase assumption in principle. |
| 0032 Web vault passkey | **No direct change** | Browser vault security remains aligned. Identity/session backend questions are separate. |
| 0033 Pricing | **Amend** | Device/own storage/model use staying free aligns. Server compute budgets, entitlement enforcement, agent metering and Library storage pricing need redesign under constrained managed services and member-owned infrastructure. |
| 0034 Assistant autonomy | **Interpret** | Authority ceilings survive. Clarify that local/prepare/act permissions do not imply backend verdict authority and that server action execution depends on the relevant control plane. |
| 0035 Sign-in and consolidation | **Supersede or deeply amend** | Its cost comparison and provider rehearsal are Supabase-centric. The post-Supabase direction may reduce the need for central identity; if still desired, evaluate it as a separate minimal identity capability, not a backend consolidation. |
| 0036 Invest calls | **Amend** | Determine which research/evaluation is deterministic/local, which market data is public distribution, and which state is a managed verdict/audit capability. |
| 0037 Sentinel managed protection | **Amend** | Control-plane direction remains important, but “server-side authority” must be explicitly organization-controlled or Dutiva-managed per capability. Customer-operated control planes fit naturally but need support/audit rules. |
| 0038 Cognitive accessibility | **No direct change** | Product behavior; unaffected except offline/degraded-state clarity. |
| 0039 Post-quantum cryptography | **Interpret** | Backend-neutral cryptographic migration becomes more important. Apply hybrid migration to portable envelopes, object encryption and control-plane channels rather than Supabase-specific transport. |

## 4. Wiki impact

| Page | Impact | Required treatment |
|---|---|---|
| `docs/wiki/Backend.md` | **Major rewrite/split** | Preserve as “current Supabase compatibility backend” during migration. Add a new backend-neutral capability/protocol page for the target. Do not erase operational detail while Supabase remains live. |
| `docs/wiki/Architecture.md` | **Amend as migration lands** | Keep the corrected current `backends/` source truth. As implementation lands, update diagrams/layers so Supabase is an adapter rather than the defining backend layer. |
| `docs/wiki/Sync.md` | **Major rewrite/split** | Separate portable sync invariants from Supabase transport details. Existing exact-retry/admission/tombstone semantics mostly survive and become conformance requirements. |
| `docs/wiki/Core.md` | **Amend** | `supabase.rs`, `remote.rs`, row sync, assistant/backend calls and product facade descriptions need backend-neutral capability language as code changes. |
| `docs/wiki/Store-and-Encryption.md` | **Interpret** | Mostly unaffected; local encrypted vault becomes even more central. Update references that assume server restore is always available. |
| `docs/wiki/Memory-and-AI.md` | **Amend** | Already aligned on device inference and vault-only vectors. Rewrite cloud inference rollout assumptions around optional managed gateways and own/device routes. |
| `docs/wiki/Home.md` | **Amend as migration lands** | The one-paragraph platform shape still centers Supabase sync because that is current implementation truth. Update it when implementation evidence changes, not merely because the target is accepted. |
| Product app pages | **Amend as each product migrates** | Each product page must state local/accountless/own-cloud/managed behavior after implementation, not before. |
| `docs/wiki/Roadmap.md` | **Amend** | Add migration phases after the founder chooses implementation scope and sequencing; acceptance alone is not implementation authorization. |
| `docs/wiki/Testing.md` | **Amend** | Add adapter conformance harness and migration/evidence requirements. |
| `docs/wiki/Build-and-Toolchain.md` | **Amend later** | Current backend validation/deployment commands are Supabase-specific and remain true for compatibility backends until adapters exist. |

## 5. Root rules and session-brief impact

| Document | Impact | Required treatment |
|---|---|---|
| `AGENTS.md` | **Amend as implementation lands** | Keep core/thin-client/server-verdict rules, but refine “server writes verdicts” into content/order/verdict authority as the new capability model is implemented. Change backend consolidation language away from Supabase-centric permanence only with the code/docs that make it true. |
| `README.md` | **Amend as implementation lands** | Backend source location and commands remain current now. Configuration stops always meaning Supabase URL/anon key only when alternative adapters are implemented. |
| `backends/README.md` | **Amend/rename later** | Currently defines product backends as Supabase trees. During migration it should distinguish compatibility backends, adapters and managed control-plane source. |
| `docs/devin/shared-rules.md` | **Amend as implementation lands** | It now separates current backend source from the accepted target. Update its backend orientation from compatibility projects to the capability model as adapters are implemented; keep isolation/secrets/self-serve rules. |
| `docs/devin/supabase-conventions.md` | **Scoped; replace/augment later** | It is already scoped as Supabase compatibility-backend conventions. As implementation lands, add backend-neutral protocol conventions rather than widening this file. |
| `docs/devin/archive/backend-*.md` | **Historical** | Each archived product brief names point-in-time Supabase validation/deploy assumptions. Do not use them as current instructions; extract still-valid conventions into current scoped documentation after checking the code. |
| `.gitlab-ci.yml`, `tool/gates_backend.sh`, backend scripts | **Implementation impact later** | Current gates validate Supabase migrations/functions. New adapter/protocol gates must be added rather than deleting live compatibility coverage prematurely. |

## 6. Documentation defects found during the audit

These defects are independent of whether ADR-0040 is accepted:

1. `docs/wiki/Architecture.md` said backend source stays in product repos,
   contradicting `README.md`, `backends/README.md` and the backend wiki's
   post-cutover source-of-truth rule. This package corrects that present-tense
   defect.
2. `docs/wiki/Home.md` summarized Backend as “what stays in the product
   repos,” another pre-consolidation remnant. This package corrects the index
   description.
3. Several docs use “server” as though it is simultaneously the sync host,
   verdict authority, AI gateway, auth provider and database. The migration
   needs precise capability names even before implementation; that wider
   correction waits for the architecture decision.

## 7. Recommended documentation sequence

1. Fix the present-tense backend-source contradiction without changing
   accepted architecture (done in this package).
2. Founder review of ADR-0040 and its open questions.
3. Because ADR-0040 is accepted, amend ADR-0001, ADR-0005, ADR-0012, ADR-0018 and ADR-0035
   first because they frame the platform-level direction.
4. Add the backend-neutral protocol spec before rewriting product backend
   docs, so product pages have precise vocabulary.
5. Keep `docs/wiki/Backend.md` as current compatibility truth while adding
   clear status banners and a new target page. Do not rewrite operational
   truth into aspiration.
6. Update `AGENTS.md`, `README.md`, Devin briefs and validation gates only
   when the first code seam exists; otherwise future sessions will treat a
   proposal as implemented fact.

## 8. What should not change

The post-Supabase move does not weaken these existing rules:

- product data isolation;
- no cross-product correlation graph;
- encrypted local vaults;
- fixed-precision money;
- exact retry and stable refusal codes;
- tombstones and server/admission ordering where shared state exists;
- no credentials in clients except member-owned endpoint credentials under
  vault-only rules;
- crisis/safety functionality independent of network or model;
- bilingual degraded states;
- self-serve export and erasure;
- no hidden activation of hosted AI;
- no free-tier or cost-saving decision that overrides privacy boundaries.
