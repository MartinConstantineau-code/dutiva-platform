# Dutiva ADR reconciliation — audit register

Baseline: [f68458b6](https://gitlab.com/martin.constantineau/dutiva-platform/-/commit/f68458b60e9d287b67747640f5af2743cdfb302d). ADR-0001's first revision was merged in !128; the remaining 35 were revised on the subsequent audit branch. The repository inventory contains 36 numbered records, none removed. This register is a documentation audit, not an independent code, security, legal or release certification.

## Review method and implementation status

Review decision scope, status, explicit supersession, cross-record consistency, redundancy, conciseness, terminology, current-state claims, enforcement boundaries and separation of architecture from specifications/evidence. Preserve founder decisions and original ADR IDs and anchors. Current-reading sections clarify supersession; dated history remains where removing it would risk losing decision provenance. The largest implementation chronology (0031) and Library/identity evidence were relocated to validation documents. Further line-level restructuring is recommended where noted; no product code, credentials, service configuration or release status was changed. Earlier full-text retrievals used main before the immutable snapshot was established; subsequent baseline inventory and file hashes were checked, but an independent historic hash match for those earlier reads is not established.

## Cross-ADR dependency and conflict matrix

| Topic | Relevant ADRs | Current interpretation / outstanding decision |
|---|---|---|
| Inference execution and operation | 0001, 0003–0006, 0011–0016, 0018, 0036 | Device, in-service/self-hosted and external are authorized. Dutiva-managed external calls use product gateway. Hosted activation is separately controlled; 0018 records off. Direct member-owned external and platform speech exceptions remain for founder reconciliation. |
| Consent and memory embeddings | 0001, 0002, 0005, 0012, 0030, 0034 | Private memory context is consent-scoped; public model weights are not personal vectors. Canadian managed corpus indexing and consent exemptions in 0005 are proposed and cannot override accepted requirements. |
| Product identity | 0001, 0002, 0019, 0026, 0035 | Separate product data; existing HR/Careers arrangement explicitly recorded, not expanded. Opt-in federation remains proposed. |
| Browser vault | 0001, 0008, 0028, 0032 | Current display lock and encrypted storage are distinct from proposed PRF protection; device-only loss and live-tab exposure remain relevant. |
| Hosting and shared assets | 0008, 0017, 0019–0028, 0030–0031 | 0027 governs /app hosts and shared deployment; 0030 permits only public model files; 0031 governs product build isolation. |
| Wellness feed, privacy, signup | 0007, 0009–0011, 0013 | Approved feed mechanics and later navigation amendments prevail over earlier layout; public counts unapproved, signup distinct from community eligibility. |
| Commercial policy | 0006, 0011, 0028–0029, 0033 | Separate free safety, operational budgets, proposed catalogue and accepted HR terms; preview is not sale activation. |
| Assistant action authority | 0001–0002, 0018, 0021–0026, 0028, 0033–0034, 0036 | Per-kind/product/org ceilings, user approval; recorded Careers auto-submit exception is consent-limited. Press memory and irreversible Library deletion require explicit reconciliation. |
| Library integrity | 0028–0030, 0032, 0034 | E2EE and within-library dedup only, pixel-consented PNG exception, no unauthorized file disclosure. Device-only recoverability and deletion semantics remain gates. |
| Investment advice boundary | 0013, 0015, 0034, 0036 | Internal-tier-only calls, external informational product, money never autonomous. Verify server read and write gates. |

## Individual findings and Devin follow-up instructions

Each row identifies the original source and the precise follow-up. High means policy, security, privacy, or enforcement consequence, not a confirmed implementation defect. Medium means maintenance, scope or implementation clarity. All rows are documentation-reviewed; executable proof is not implied.

| ADR / source | Sections | Priority | Follow-up / acceptance criteria |
|---|---|---|---|
| [0001](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0001-native-platform.md) | §§2–5, 6, Open questions | High | Clarified inference authorization, product gateways, browser security and recorded exceptions in !128. Resolve routing exceptions, sync policy, consent and identity scope; remove mutable provider configuration and verify device coverage in the platform spec. |
| [0002](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0002-identity-and-cross-domain-memory.md) | Decision 4–5; Rules for code; Nov 27 amendment | High | Keep separate product data and explicit carry; reconcile HR/Careers and public model store exceptions. Prove share-target consent and erasure; keep federation proposed. |
| [0003](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0003-voice-processing.md) | Decision 1–2; Rules for code | High | Define speech input/output retention and routing separately. Prove platform cloud and own-provider consent boundaries; do not infer authorization from a fallback. |
| [0004](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0004-voice-sources.md) | Decision; Rules for code; Nov 13–22 amendments | High | Keep proposed status and individually approved rules distinct. Consolidate speaking source precedence after founder acceptance; extract engine pins and benchmarks to voice specifications, preserve licensing, safety and device gates. |
| [0005](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0005-local-first.md) | Decision 1, 3–5; Rules for code | High | Define offline capability matrix, network-independent crisis rules, authoritative sync conflict semantics and degraded states. Resolve Canadian inference consent and public knowledge vs personal memory indexing before implementing. |
| [0006](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0006-who-pays.md) | Decision; Rules for code | High | Reconcile cap semantics, own-provider exceptions, free safety and ADR-0033 commercial policy. Put dated costs and usage tier values in billing specifications. |
| [0007](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0007-wellness-social-first.md) | Decisions 1–9; proposed amendment | High | Keep social safety and private/public boundaries; align navigation and feed with 0009/0010. Prove server access segregation and listener readiness; distinguish app signup from community admission. |
| [0008](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0008-web-apps.md) | Decisions 1–7 | High | Use canonical per-app origin, PWA worker/core and browser vault boundaries; distinguish display lock from PRF wrapping. Test storage persistence, unsynced data loss, voice and public model exceptions. |
| [0009](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0009-wellness-feels-social.md) | Decisions 1–6 | Medium | Preserve approved ranking, privacy and anti-engagement choices; update design spec for Circles feed and private moments. Do not silently approve the outstanding design. |
| [0010](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0010-wellness-home-grove.md) | Decisions 2–4; Nov 29 and Dec 1 amendments | Medium | Maintain five places, Messages and Grove in Circles, move detailed visual instructions into design spec after checking anchor consumers; keep unapproved counters and asset licensing gates. |
| [0011](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0011-wellness-open-signup-ai-invite.md) | Decisions 1–4 | High | Test self-serve registration, fail-closed hosted AI entitlements and universal safety. Resolve community access separately from account registration. |
| [0012](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0012-wellness-own-model-own-storage.md) | Decisions 1–5; Nov 22 amendment | High | Separate model selection from storage/sync choice. Validate private endpoint classification, credential scope, safe server switching and explicit deletion. Resolve direct external own inference. |
| [0013](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0013-invest-steadying.md) | Decisions 1–7; Open questions | Medium | Keep approved defaults, product-local feeling data and external informational boundary. Verify financial and safety safeguards against ADR-0036; relocate UI rules to product spec. |
| [0014](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0014-wellness-own-voice.md) | Decisions 1–6 | High | Retain member-owned speech credential exception pending gateway resolution; verify recognition privacy and safe output source enforcement. |
| [0015](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0015-invest-tally-own-and-device-models.md) | Decisions 2–8; amendment | High | Use shared plugin/store, keep product-local threads and server action validation; prove local financial output limits without claiming prompt equivalence to server gates. |
| [0016](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0016-wellness-mind-on-the-phone.md) | Decisions 1–7; final amendment | Medium | Retain pinned downloads, permission, integrity and lifecycle; remove obsolete local-server instructions from active engineering guidance. Verify physical hardware. |
| [0017](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0017-one-shared-look.md) | Decision; Nov 22 amendment | Medium | Shared semantic tokens, access settings and title-face exceptions govern. Verify generator, contrast and website source; move concrete values to token spec. |
| [0018](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0018-one-ai-pattern.md) | Decision; Nov 22 and Nov 28 amendments | High | Consolidate dutiva/device/own routing, service activation, per-product facades and public model sharing. Resolve external own route; preserve safety, consent, no cross-product data. |
| [0019](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0019-hr-press-ops-sentinel-native.md) | Decisions 1–10; Build order | Medium | Shared source is not shared product binary or backend. Verify retired stand-ins, product-owned repos and narrower domain rules. |
| [0020](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0020-hr-native-workspace.md) | Decisions 2–7, 10 | High | Use current HR host and Ellis context rules. Prove cached organization permissions and revocation, outbox idempotency, signing and migration. |
| [0021](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0021-hr-advisor-ai.md) | Decisions 1–7; Dec 6 amendment | High | Use Ellis for public naming; keep internal API identifiers. Local model has no automatic workspace context or write proposals; test deterministic core versus model actions. |
| [0022](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0022-press-native.md) | Decisions 1–7 | High | Keep organization isolation, human publishing and action ceilings; reconcile low-risk record writes and explicit memory exception with 0034. |
| [0023](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0023-ops-native.md) | Decisions 1–7 | High | Keep consultant scope/expiry and role-based authority, exact money, no external correspondence transmission; verify action ceilings. |
| [0024](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0024-sentinel-native.md) | Decisions 1–8 | High | Keep authorization, tenant and server enforcement, audit and no autonomous remediation; validate enforcement and deferred feature exclusions without altering domain limits. |
| [0025](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0025-one-marketing-site.md) | Decisions 1–7; Cutover | Medium | Use 0027 deployment; preserve public/indexable factual bilingual pages, no shared account, honest release status. Reconcile remaining interactive routes. |
| [0026](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0026-careers-native-app.md) | Decisions 2–9 | High | Record HR/Careers shared account/backend exception; founder to decide product boundary. Test candidate/employer isolation, consented auto-apply and revocation. |
| [0027](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0027-one-project-app-subdomains.md) | Decisions 1–5; Nov 28/Dec 4 amendments | High | One hosting project, separate origins and secrets. Verify rollback blast radius, headers, routing, offline scope and actual preview/live states. |
| [0028](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0028-library-native-app.md) | Decisions 1–14; release gates | High | Preserve E2EE, key recovery, device/own storage and privacy; apply 0029 dedup exception and 0033 price status. Validation history extracted; verify hardware, storage and legal gates. |
| [0029](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0029-shelf-compression-dedup.md) | Decisions 2–9; Gate 2 | High | Byte identity except consented PNG pixel transform; preserve metadata limits, integrity, dedup privacy and safe garbage collection. Benchmarks extracted; physical platform gates remain. |
| [0030](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0030-shared-model-store.md) | Decisions 1–7; Blink amendment | High | Only pinned public assets and minimal manifest; prove opt-out, integrity and platform sharing without private memory vectors. |
| [0031](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0031-per-product-cores.md) | Decision 1–6; Consequences | Medium | Preserve owned facades, product-only builds, test-only aggregate surface and no production preview. Migration log extracted; verify generated binding and feature checks. |
| [0032](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0032-web-vault-key-on-the-passkey.md) | Decisions 1–5; Invest preview | High | Proposed; distinguish cold key protection from live-tab display lock. Verify PRF migration, recovery and physical authenticators before general rollout. |
| [0033](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0033-pricing.md) | Decisions 1–8; preview amendments | High | Separate accepted HR terms, proposed catalogue and preview status. Validate billing entitlements and margin guard before activation; pricing cannot grant autonomous action authority. |
| [0034](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0034-assistant-autonomy.md) | Decisions 1–10; final consent and close-out amendments | High | Consolidate current autonomy rules and exceptions; resolve Press memory and Library permanent deletion, stale org ceilings and grouped actions. Verify consent, revocation, logs and failure recovery. |
| [0035](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0035-sign-in-and-consolidation.md) | Decision proposed 1–10; provider candidates; open questions | High | Keep proposal status and pairwise/legal gates; no federation or consolidation authorized. Rehearsal extracted; verify linking and Supabase acceptance before approval. |
| [0036](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/f68458b60e9d287b67747640f5af2743cdfb302d/docs/adr/0036-invest-calls.md) | Decisions 1–10 | High | Enforce internal-tier tailored calls in writer/read/tool/export boundaries; no brokerage execution or autonomous money. Verify hosted-AI availability, evidence provenance, strategy specs and legal review. |

## Founder decisions still required

1. Confirm whether already accepted direct member-owned external chat/speech and platform cloud recognition are narrow exceptions to the product gateway rule, or must be redesigned. Until then do not expand them or distribute Dutiva credentials.
2. Decide whether Careers remains an HR product surface sharing accounts/project or becomes a separately authenticated product; if separate, require a reviewed migration, employer/candidate access and erasure plan.
3. Resolve ADR-0005's proposed Canadian managed-inference consent exemption and corpus embedding placement against ADR-0001. Define consent scope and authoritative conflict policy for personal and organization sync.
4. Decide whether Press's preauthorized memory keeping is a narrow exception to per-memory confirmation, and prohibit irreversible Library deletion under reversible act unless a distinct policy is approved. Preserve Careers' existing recorded consent exception.
5. Decide proposed ADR-0004/0005/0006/0032/0035 and partial approvals on their merits. Do not promote statuses through editorial changes.

## Devin execution directive

For each numbered row, work against the current repository and product-owned specifications. Read the entire ADR and its listed dependencies; distinguish explicitly accepted decisions, proposals, dated observations and current implementation. Update the authoritative ADR first and its references/specifications in the same changeset. Preserve decision IDs and existing anchors, or provide explicit redirects. Do not alter product authority, privacy, safety, consent, credentials, identity, commercial activation or model availability without a recorded approved decision. Move detailed technical choices and evidence to owned specs/validation records, preserving original provenance and release gates. Test the relevant negative authorization cases and report actual results; never claim hardware or production proof from a compile check. Submit focused changes for review with before/after size, references checked, open issues and CI results. Do not merge unresolved policy changes as if approved.

## Validation scope

All 36 ADR files present; 35 modified in this tranche. All 36 were re-fetched on the audit branch for a heading/filename check; each of the 35 contains exactly one Current reading section. Markdown links to numbered ADR filenames had no missing targets in that check. This does not validate all anchors, links to other documents, domain implementation, legal claims, or runtime behavior. CI results must be checked separately. No change to production settings is authorized by this register.

## Round 3 — consolidation and enforcement trace (2026-12-07)

Baseline: [8a748e80](https://gitlab.com/martin.constantineau/dutiva-platform/-/commit/8a748e80f9498782a2a2fd7df6dd33d7efb47212). The previous round's 36 ADR revisions were merged. This round consolidates two high-impact records and the agent guidance without authorizing any new inference route, action kind, service activation or identity architecture.

| Record | Before (characters) | After (characters) | Change |
|---|---:|---:|---:|
| ADR-0018 | 16,870 | 7,321 | -56.6% |
| ADR-0034 | 26,704 | 12,645 | -52.6% |
| Combined | 43,574 | 19,966 | -54.2% |

Original text is preserved in [0018 history](0018-assistant-history.md) and [0034 history](0034-autonomy-history.md), with ADR-relative links adjusted. Original section headings remain in the active ADRs so existing heading links still resolve. AGENTS.md now distinguishes Dutiva-managed credentials from recorded own-endpoint exceptions, names the HR/Careers and public-model-store exceptions, and points to product-owned binding surfaces. No unresolved founder decision has been silently closed.

### Link and CI verification

Read all 36 ADRs at the round branch and checked 218 relative Markdown link occurrences against the repository tree; no missing files. Verified all 17 distinct referenced heading anchors using the same slug convention as the existing checker. Also checked 20 relative links in eight existing validation records and 12 in AGENTS.md; no missing files, and the one validation anchor was already verified. This is outgoing link validation in the named scope, not verification of external URLs or all links from the rest of the repository. The new shared-runner `adr-links` job invokes `dart tool/check_docs.dart --adr-links-only` to protect these links and anchors on future pipelines; the normal no-argument full checker remains unchanged in scope.

### Static enforcement evidence, not test execution

The following platform source was inspected at the round branch. Test names indicate existing regression coverage, not passing test results for this audit.

| Boundary | Source and evidence | Still to prove |
|---|---|---|
| Hosted AI operational choice | `core/dutiva-core/src/brain.rs`: `pick_brain` maps unset/dutiva to device when cloud is off and preserves own/device. Two tests cover the on/off choice. | Actual server routes disabled across every applicable product; fail-closed behavior for unavailable device engines. |
| Own endpoint and credentials | `brain.rs`: `set_own_model_of` forgets a kept key when the configured address changes without a new key, and returns only a has-key flag. `model_api.rs`: `chat_base` permits HTTPS and private HTTP only; `assistant.rs` contains address tests. | End-to-end credential isolation across redirects, probes, errors and provider changes; review actual request paths and server policy. No direct-route policy decision made. |
| Autonomy ceilings and approval | `agent.rs`: `ceiling` matches the eight kinds in ADR-0034. `agent_approve` expires proposals, checks organization-off ceiling, and calls the ordinary apply path; tests cover kind ceilings, act limits, expiry, decline and changed items. | Fresh organization revocation when offline, atomic daily-limit enforcement across workers, mixed-kind plans and server-side consent checks. Cached organization ceilings are not proof of current server permission. |
| Memory consent and erasure | `memory.rs` has named tests for unconfirmed drafts, device-only exclusion, carried-copy consent, consent revocation, expiry, tombstones and sign-out. | Inspect product-specific server context, deletion propagation, and the distinct Press memory exception; verify real device and server behavior. |

The previous merge pipeline was reported successful with warnings; its returned job listing showed failed optional `voice-local` and `voice-tuning` jobs (allow_failure). This is not evidence of passing voice builds or the full Rust/Dart gates. The new MR's pipeline and job status must be checked separately. No application code or production environment was changed. Remaining full-ADR rewrites (especially ADR-0004), complete code/authorization verification across product repositories, physical-device tests and legal review remain open.

## Round 4 — platform, voice and backend enforcement

See [the detailed round 4 audit](adr-round-4-backend-enforcement.md). Two additional active ADRs were reduced by 56.1% combined; the voice/wiki and two replication specifications were reconciled. Six backend repositories (including Careers via HR) were statically sampled at pinned refs. High-priority findings: confirmation replay after consent withdrawal, Careers stale/non-atomic auto-submit checks, endpoint redirect verification and voice server activation safety/consent review. The apparent Invest calls read-policy gap is already addressed by later migration 0037 in source; deployment and negative tests remain open. All product backend repositories were read-only. Round 4 is stacked on the unmerged round 3 branch; CI and founder gates remain separate.

## Round 5 — implementation remediation

See [round 5 remediation and verification](adr-round-5-remediation.md). Invest !16 and HR !10 are draft corrective MRs; Wellness access denied, proposed SQL and test preserved here. Native own-provider redirect hardening committed; browser and server voice gates remain open. No runtime tests executed or migrations applied; quota still blocks required checks. Round 5 is stacked on round 4.

## Round 6 — authorization integrity and consent protocol

See [round 6 audit](adr-round-6-authorization.md). HR !10 now binds exact board provenance and includes a two-session contention test; the platform candidate fails closed on missing/malformed organization policy. Local Node Fetch redirect test passed five statuses, Chromium worker attempts timed out. Consent revision protocol, browser integration, voice safety and full organization revocation remain proposed. No live migration, external application or production change.

## Round 7 — transactional corrections and executable contract fixtures

See [round 7 report](adr-round-7-verification.md). Local memory consent/outbox atomicity and HR !10 atomic settlement are committed candidates; Rust and SQL regression tests remain unexecuted. The proposed consent reference model passed 12/12 local Node tests, and a separate browser worker fixture was blocked by Chromium administrator policy before test execution. No production protocol implementation, deployment or policy acceptance is implied.

## Round 8 — consolidated reviews and transactional consent verification

See [round 8 integration report](adr-round-8-integration.md). Consolidated five platform MRs into !131 (documentation to main) and !134 (code draft on round 4); closed superseded !130/!132/!133 with branches retained. Extended local memory/outbox transactions to remaining mutations, with unexecuted Rust tests. Reran 12 Node tests and executed 10 SQLite reference tests including concurrent writers and stale creates, all passed. Verified legacy insert/mirror paths that must be addressed in coordinated consent cutover. Required CI and production implementation still blocked; no deployment.

## Round 9 — replay and ambiguous delivery integrity

See [round 9 release handoff](adr-round-9-release-handoff.md). Platform !134 corrects queued confirmation overlay of withdrawn consent; HR !10 treats ambiguous dispatch as unconfirmed and stops retaining upstream response bodies. Reran 22 reference tests; four isolated SQLite statement checks and three actual pure TypeScript helper test groups passed, plus strict helper typecheck. Product integration tests, CI quota, Wellness access and coordinated consent/authorization decisions remain outstanding. No new MR or deployment.

## Round 10 — synchronization cleanup and test gates

See [round 10 report](adr-round-10-test-gates.md). Platform !134 makes deletion acknowledgement and remote tombstone cleanup transactional; two unexecuted Rust tests added. HR !10 adds a required CI job for its actual pure submission helper. Locally 32 cases/groups passed across five reference/query/helper suites (including reproduction of old cleanup failure), and strict helper typecheck passed. Full integration and release blockers remain; no new MR or deployment.

## Round 11 — compliance traceability and post-merge acceptance

See [architecture compliance matrix](adr-compliance-round-11.md) and [ADR blob inventory](adr-compliance-snapshot.json). All 36 ADRs mapped at grouped-decision level, with 18 individual high-priority controls, pinned product snapshots, evidence classes and closure gates. All six locally tested files match merged source; 32 local cases/groups and strict helper typecheck passed. Post-merge main pipelines for platform, Invest and HR failed on quota, including Invest deployment jobs. No full product acceptance certificate, policy approval or production deployment verification. Clause-level mapping and actual runtime acceptance remain outstanding.

## Round 12 — coordinated authorization contracts

See [round 12 implementation contracts](adr-round-12-contracts.md). Added withheld-execution existing-row consent v2 SQL candidates and disposable DB fixtures for Invest/Wellness outside deployable migrations; 12 new receipt adapter tests passed, 32 existing cases/groups rerun successfully (44 total), strict helper typecheck passed. SQL source checks only; no PostgreSQL execution. Browser, organization and voice contracts and 10 review decisions specified; no policy approval, production integration, deployment or change to accepted ADRs implied. CI and Wellness access still block runtime closure.

## Round 13 — consent creation and migration compatibility

See [round 13 report](adr-round-13-compatibility.md). Added withheld-execution versioned create RPC candidates and disposable SQL fixtures for both products, read-only privilege/trigger/RLS inventory, and legacy operation plus account-withdrawal receipt adapters. 12 new Node tests passed; 44 previous cases/groups rerun successfully (56 total). SQL structurally inspected, not executed. Production client migration, old-writer cutover, receipt/compatibility policy and runtime validation remain outstanding; no new policy or activation.

## Round 14 — rejected privacy operations and integration gate

See [round 14 client privacy report](adr-round-14-client-privacy.md). Actual candidate Rust pull overlay preserves rejected withdrawal and content-free deletion; three Rust tests written, unexecuted. Eight new isolated SQL tests passed on hash-matched merged memory schema and candidate SQL statements; 56 previous cases/groups rerun (64 total), strict TypeScript helper check passed. Full v2 integration, rejected-operation recovery UX, real PostgreSQL/Rust tests and legacy cutover remain outstanding. Draft correction, no production activation.

## Rounds 15–20 — finite closure program

See [closure report](adr-rounds-15-20-closure.md). Existing draft !138 extended with explicit withdrawal retry/grant gating, proposed Wasm own-XHR refusal, local originating-organization binding and schema 41, isolated worker and voice request-binding tests, and 359 decision/rule anchors across all 36 ADRs. 64 prior and 24 new cases/groups/subchecks passed (88 total); actual Rust/PostgreSQL/browser/product authorization tests and production integration still blocked. No new MR layer or deployment, and no architectural acceptance certificate.
