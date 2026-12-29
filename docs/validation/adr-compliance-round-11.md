# Architecture compliance traceability — round 11

**Assessment date:** 2026-12-07. **Baseline:** platform main 70ca4758ee3ea14b9fa6adc987334a77e1bb51ba.
**Overall conclusion:** not certified for production. All 36 numbered ADRs
are indexed below, with decision groups, candidate enforcement locations,
evidence level and acceptance tests. This is an ADR-level grouped
traceability baseline, not an exhaustive atomic-clause audit. The
source path references identify where to investigate; a path, named test
or accepted ADR is not proof of its implementation. All grouped requirements
must be split into individual controls as verification proceeds. Do not mark
an entire ADR compliant from one positive test.

## Pinned repositories

| Scope | Commit |
|---|---|
| Platform | [70ca4758](https://gitlab.com/martin.constantineau/dutiva-platform/-/commit/70ca4758ee3ea14b9fa6adc987334a77e1bb51ba) |
| Invest | [8f9d6419](https://gitlab.com/dutiva-canada/invest/-/commit/8f9d64197131f7f3d3c2743c107d88e248bf3a70a7bcea5691c999535e467aaa) |
| HR/Careers | [4c97f1ff](https://gitlab.com/dutiva-canada/hr/-/commit/4c97f1ffb091fdb825ef99096ddfdacedca5443546b1ff100f12bf03257fe322) |
| Wellness | [d4957431](https://gitlab.com/dutiva-canada/wellness/-/commit/d495743187e50a83ee750345e5e46d05a36c67aa24235ae8f10c34e290e3a8d8) |
| Press | [b3a5836f](https://gitlab.com/dutiva-canada/pr/-/commit/b3a5836f087871e67044e35ed45503e42ac91d00028bf37c5a386cefb17b6ca3) |
| Ops | [75f99068](https://gitlab.com/dutiva-canada/ops/-/commit/75f990688d9560b8d2fe1920b6e49e78d5b518ec663ccf98955874c89856c89d) |
| Sentinel | [fab9a34a](https://gitlab.com/dutiva-canada/cyber-security/-/commit/fab9a34ac9fb70a763838c5c70bbeb131bba981f34627b76d0730cb331c79f97) |

## Evidence legend and maintenance

- **S**: source inspected or path identified; coverage differs by row.
  Backend-specific static observations are in the round 4 report.
- **T**: relevant test source identified, not necessarily run.
- **L**: narrowly scoped local test executed at hash-matched source;
  only the identified helper, model or statement was tested.
- **P**: proposed or partial policy; do not treat as accepted.
- **G**: required runtime, release or policy gate still open.
- No ADR has a complete end-to-end acceptance certificate in this pass.
  Source entries prefixed “core:” are relative to core/dutiva-core/src.
  Other paths without repo names refer to the platform. For prior backend
  line-level evidence see [round 4](adr-round-4-backend-enforcement.md).
  The latest source snapshots above do not imply a full re-audit of every
  backend since round 4. “D” is a numbered decision in the ADR, not a new
  requirement identifier; explicit supersession and approved amendments
  govern. Historical sections and proposals are not newly binding.

## All 36 ADRs

| ADR / policy status | Decision groups / required scope | Implementation and test locator | Evidence | Acceptance and remaining gaps |
|---|---|---|---|---|
| [0001](../archive/adr/0001-native-platform.md) — Accepted | D1–6: clients, product core, storage, server authority, memory, inference and hardware | core: lib.rs, store.rs, memory.rs, row_sync.rs, brain.rs; tool/check_product_features.sh; ADR-0031; ADR-0008 | S/T; L for consent/query fixtures only | Run product-feature/binding builds, server verdict denial, encrypted-vault inspection, consent and residency checks, actual device performance. Resolve sync/route policy. |
| [0002](../archive/adr/0002-identity-and-cross-domain-memory.md) — Accepted; identity direction amended | D1–6, carry answers, federation conditions: separate identity, confirmed explicit copies, no correlation, no HR receiver, no device-only carry | core: memory.rs; packages/dutiva_carry; ADR-0026/0030/0035 | S/T; open identity exception | Negative carry tests (draft, device-only, HR, consent); inspect backend/account/analytics correlation; legal and pairing review before federation. |
| [0003](../archive/adr/0003-voice-processing.md) — Accepted | D1–5 and voice packs: microphone gesture, recognition order, speaking order, no audio retention, core routing | core: voice.rs, speech.rs, call.rs; packages/dutiva_voice; Wellness portal-voice handler | S/T; G | Voice route test, platform consent, no generated crisis speech, capture gesture, cache/analytics exclusion; verify actual devices and configured processor. |
| [0004](../archive/adr/0004-voice-sources.md) — Proposed; approved amendments | D1–8 and amendments: voice identity, one voice per call, fixed safety, exact parts, bilingual, CPU/store/browser gates | core: voice.rs, lipsync.rs, pronounce.rs, speech.rs; tool/check_voice_builds.dart, build_web_june.sh, june_packs.dart | S/T; P/G | Prove no mid-call voice switch, integrity/CPU isolation, timing, pinned packs, real listening and browser performance; donor permission/withdrawal before release. No June server activation. |
| [0005](../archive/adr/0005-local-first.md) — Proposed | D1–7: offline and degraded modes, safety, model selection, local knowledge, Canadian service proposal | core: offline.rs, safety.rs, row_sync.rs, brain.rs; ADR-0018 | S/T for accepted overlapping controls; P | Exercise offline reads, writes and recovery; safety independent of network. Resolve Canadian consent, corpus embeddings and service policy. |
| [0006](../archive/adr/0006-who-pays.md) — Proposed | D1–7: free device use, safety unmetered, entitlement, spend ceilings, no advertising/data sales, rollout | ADR-0033; backend provider/entitlement checks; site/lib | S for prior routing review; P/G | Check safety at quota and no subscription, fail-closed server entitlements, hard/soft budget semantics, activation and no ad/data-sale paths. |
| [0007](../archive/adr/0007-wellness-social-first.md) — Accepted; feed amended | D1–9: private/public split, navigation, social mechanics, listeners, moderation, private record, joining, access and exclusions | core: community.rs, safety.rs, memory.rs; apps/wellness; ADR-0009/0010 | S/T; G | Test private/public server isolation, author-only metrics, moderation/listener readiness, admission and accessibility; no cross-domain exports. |
| [0008](../archive/adr/0008-web-apps.md) — Accepted | D1–7: Wasm/PWA, parity exceptions, worker core, encrypted browser vault, distinct origin, browser qualification | packages/dutiva_web; tool/build_web_core.sh, check_pwa.dart; ADR-0027/0032 | S; G | Run browser-vault, cold storage/lock, worker isolation, quota/eviction, headers/origin, real Chromium and Safari. Redirect-safe own transport still missing. |
| [0009](../archive/adr/0009-wellness-feels-social.md) — Proposed; founder-selected mechanics | D1–6: feed without hooks, local ranking, private moments, check-in fade, quiet following and profiles | core: community.rs, topics.rs, moments.rs; docs/specs/wellness-social-feed.md; apps/wellness | S for paths; P/G | Check chronological following, local ranking, hard-topic exclusion, no private content disclosure, author-only counts and no engagement loops. |
| [0010](../archive/adr/0010-wellness-home-grove.md) — Accepted in part | D1–4 and navigation amendments: five places, Grove in Circles, Messages, approved art and unresolved counts | apps/wellness; packages/dutiva_design; docs/specs/wellness-four-places.md | S for paths; P/G | Widget/golden tests, actual navigation and French text, accessibility, licensing; no unapproved counters. |
| [0011](../archive/adr/0011-wellness-open-signup-ai-invite.md) — Accepted | D1–4: open account, gated hosted AI, universal safety, member models | core: account.rs, brain.rs, safety.rs; Wellness mira-chat handler and provider chain | S/T; G | Prove registration, invitation/entitlement denial, hosted off, own-model consent, free crisis and separate community admission. |
| [0012](../archive/adr/0012-wellness-own-model-own-storage.md) — Accepted; D1 superseded | D1–5 and own-cloud amendment: three brains, independent storage scope, safety, endpoint and key rules | core: brain.rs, assistant.rs, model_api.rs, memory.rs, supabase.rs; apps/wellness | S/T; G | Verify independent sync and inference settings, scoped secrets, export/deletion, explicit endpoint change and redirect controls. Resolve direct external route. |
| [0013](../archive/adr/0013-invest-steadying.md) — Proposed; selected defaults | D1–7: check-in, plan-first, sleep-on-it, quiet looks, feeling log, Tally safety, product-local feelings | core: steady.rs, checkin.rs, tally.rs, safety.rs; apps/invest; ADR-0036 | S for paths; P/G | Test approved defaults and local-only feelings, no autonomous financial action or external calls, crisis path. Unapproved UX choices remain proposed. |
| [0014](../archive/adr/0014-wellness-own-voice.md) — Accepted | D1–6: member-owned speech, vault-only key, disclosure, safety, call voice and core routing | core: own_voice.rs, voice.rs, http.rs; Wellness portal-voice handler | S/T; G | Native redirect regression; browser blocked; explicit mic action and provider disclosure, no own generated crisis reply, secrets not synced/exported. |
| [0015](../archive/adr/0015-invest-tally-own-and-device-models.md) — Accepted | D1–8 plus browser amendment: three brains, on-device/own, safety, private local threads, permitted portfolio context and server-confirmed proposals | core: tally.rs, brain.rs, assistant.rs, safety.rs, calls.rs; Invest invest-ai handler | S/T; G | Check local export/wipe, stale context, no authoritative local verdict or external tailored calls; server confirmation and financial boundaries. |
| [0016](../archive/adr/0016-wellness-mind-on-the-phone.md) — Accepted; runtime amended | D1–7 and browser/plugin amendments: pinned models, capability, opt-in, lifecycle, removal | packages/dutiva_device_ai; tool/fetch_web_gemma.sh; core: brain.rs; ADR-0030 | S; G | Check hash, download permission, insufficient RAM, lifecycle/removal, no local server, actual Android/browser capability and unavailable hosted fallback. |
| [0017](../archive/adr/0017-one-shared-look.md) — Accepted; visual amendments | D1–6 and palette/type/access decisions: shared tokens, both themes, native and product separation | packages/dutiva_design, dutiva_access, dutiva_l10n; tool/gen_tokens.dart, gen_strings.dart | S; G | Run generation drift, golden/contrast/accessibility, native typography, bilingual parity. Shared design not shared private storage. |
| [0018](../archive/adr/0018-one-ai-pattern.md) — Accepted | D1–10 and amendments: execution choices, core turn ownership, plugin, safety, keys, local conversations, proposals and isolation | core: brain.rs, assistant.rs, memory.rs, model_api.rs, http.rs, safety.rs; packages/dutiva_assistant, dutiva_device_ai | S/T; G | Run cloud-off/on, crisis, native redirects, real browser, vault/export/sign-out, product context restrictions and no server activation without approval. |
| [0019](../archive/adr/0019-hr-press-ops-sentinel-native.md) — Accepted | D1–10: native products, repo/project isolation, no demos, design, safety and offline assistant | apps/hr, press, ops, sentinel; core: *_facade.rs; tool/check_product_surface.py; ADR-0031 | S; G | Prove production builds exclude preview/other products; verify backend projects and migration, no legacy HR rows copied, store qualification. |
| [0020](../archive/adr/0020-hr-native-workspace.md) — Accepted; cutover amended | D1–10: HR workspace, parity, project, tenant cache, roles, sign-in, Ellis, docs, export/erase, retirement | core: hr.rs, hr_access.rs, hr_actions.rs, hr_documents.rs, hr_export.rs, hr_close.rs, hr_work.rs; HR backend | S; G | RLS negative tests and expired/revoked members, queued writes, signing/templates, export/delete, release parity and live routing. |
| [0021](../archive/adr/0021-hr-advisor-ai.md) — Accepted; name amended | D1–7 and amendments: Ellis, three brains, context, safety, local history, no local writes, disclaimers | core: hr_advisor.rs, hr_models.rs, hr_agent.rs, brain.rs; HR advisor-chat | S; G | Verify local model receives user-entered only; no workspace/tool writes from own/device, deterministic sweeps distinct, server grounding and French/English hedge parity. |
| [0022](../archive/adr/0022-press-native.md) — Accepted | D1–7: Press self-serve, domain lifecycle, cached organization, Paige, public newsroom and client parity | core: press.rs, press_desk.rs, press_ops.rs, press_paige.rs; Press _shared/auth.ts and press-ai/router.test.ts | S/T; G | Test membership, role, no send/publish, explicit memory confirmation exception, server writes and public newsroom isolation. |
| [0023](../archive/adr/0023-ops-native.md) — Accepted | D1–7: Ops tenant/consultant, domain lifecycle, money, Helm and no transmission | core: ops.rs, ops_finance.rs, ops_governance.rs, ops_helm.rs; Ops _shared/auth.ts and ops-ai/router.test.ts | S/T; G | Test consultant expiry/module isolation, exact amounts, shared records require approval, no external transmission and fresh permission. |
| [0024](../archive/adr/0024-sentinel-native.md) — Accepted | D1–8: Sentinel tenancy, rules, asset authorization, Vigil, read-only probes, deferred integrations and parity | core: sentinel.rs, sentinel_book.rs, sentinel_vigil.rs, sentinel_tests.rs; Sentinel _shared/auth.ts and sentinel-ai/router.test.ts | S/T; G | Deny unverified targets, cross-tenant access and automated remediation/verdicts; verify probe authorization server-side, audit, rate limit and revocation. |
| [0025](../archive/adr/0025-one-marketing-site.md) — Accepted; hosting superseded | D1–7 and cutover: one public site, facts, bilingual, accurate availability, no account, marks and redirects | site/lib, site/content, site/public, site/redirects.json; ADR-0027/0033 | S; G | Build crawlable site, check factual preview wording, links/redirects, no private sessions/cookies, product facts and actual deployed hosts. |
| [0026](../archive/adr/0026-careers-native-app.md) — Accepted | D1–12: candidate-only app, HR shared backend, own vault, candidate/employer separation, board, Claire, consented agent and erase | core: careers.rs, careers_facade.rs, careers_claire.rs; HR 0264 and candidate-job-agent; apps/careers | S/T; L for helper only; G | Run SQL privileges and contention, exact employer, stale consent, ambiguous outcome/recovery, candidate-only RLS, export/erase; resolve identity scope. |
| [0027](../archive/adr/0027-one-project-app-subdomains.md) — Accepted; amendments | D1–5 and hosting amendments: site in platform, shared deployment, distinct /app origins, retired stand-ins | site/vercel.json, site/redirects.json; tool/deploy_web.sh; apps/ | S; G | Verify real host routes, headers, worker scope, separate credentials/storage, no production stand-ins and shared rollback blast radius. |
| [0028](../archive/adr/0028-library-native-app.md) — Accepted | D1–14: Library privacy/E2EE, keys/recovery, local search, sync/own, no public sharing, Alma and billing | core: library.rs, shelf.rs, shelf_crypt.rs, shelf_own.rs, shelf_s3.rs; docs/specs/shelf-format.md; apps/library | S/T; G | Ciphertext-only server proof, key recovery and loss, own-store and local-only, export fidelity, restore, quota and no irreversible autonomous deletion. |
| [0029](../archive/adr/0029-shelf-compression-dedup.md) — Accepted | D1–10: shelf@2 compression, within-library dedup, lossless/PNG exception, reconstruction, billing and measured claims | core: shelf_pack.rs, shelf_transform.rs, shelf_crypt.rs; docs/specs/shelf-format.md; tool/shelf_bench.py | S/T; historical benchmark; G | Run byte/pixel reconstruction, metadata limits, authenticated chunk tamper, dedup isolation, garbage collection, native JXL gate and truthful billing. |
| [0030](../archive/adr/0030-shared-model-store.md) — Accepted | D1–7 and Blink: public pinned files, integrity, platform stores, holder/removal, opt-out and consent | packages/dutiva_device_ai; tool/fetch_web_gemma.sh, fetch_web_ear.sh; ADR-0016; original validation history | S for paths; G | Prove no private vectors/keys/contexts shared, manifest presence disclosure, hash on load, opt-out, stale-holder cleanup, platform access controls. |
| [0031](../archive/adr/0031-per-product-cores.md) — Accepted | D1–6: product features/facades, per-product bindings, no production preview and retired stand-ins | core: *_facade.rs, lib.rs; tool/check_product_features.sh, check_product_surface.py; packages/dutiva_bridge | S; G | Run feature/build and generated-export checks on all eight products, negative symbol/preview isolation, binding parity. Wear preview exception not a release. |
| [0032](../archive/adr/0032-web-vault-key-on-the-passkey.md) — Proposed | D1–5: enrol/unlock, PRF key wrapping, opt-out, unsupported authenticators and lost passkeys | packages/dutiva_web; ADR-0008; prior browser-vault pipeline | S for paths; P/G | Actual browser/authenticator, cold key vs live core, recovery/eviction and migration tests; display-only lock disclosure. No full PRF rollout claim. |
| [0033](../archive/adr/0033-pricing.md) — Accepted HR and preview amendments; other offers proposed | D1–8 and amendments: accepted HR pricing, other proposed plans, preview, bundles, price stability and agent budget | site/lib; HR entitlement and billing source requires follow-up; ADR-0006 | S for paths; P/G | Verify price copy, server entitlements, preview not sales, accepted HR terms, no safety paywall, no cross-product correlation through bundle codes. |
| [0034](../archive/adr/0034-assistant-autonomy.md) — Accepted; recorded exceptions unresolved | D1–10 and amendments: levels, ceilings, proposals, limits, logs, organization, schedules, Careers consent and Press memory | core: agent.rs, hr_actions.rs, hr_agent.rs; HR 0264; product ceiling migrations; ADR-0028 | S/T; L for helper; G | Run action ceilings, invalid policy, role/tenant revocation, grouped partial failure, atomic cap, pause/log/undo; resolve Press retention and irreversible deletion. |
| [0035](../archive/adr/0035-sign-in-and-consolidation.md) — Proposed | D1–10: identity-only opt-in, pairwise identifiers, special domains, legal gate, local sign-in and erasure | tool/rehearse_keycloak_suite.py and related rehearsal scripts; ADR-0002/0026 | Historical synthetic evidence; P/G | No production federation/consolidation; prove pairwise linking/unlinking, no HR/Wellness federation, PIA/legal and actual Supabase integration before acceptance. |
| [0036](../archive/adr/0036-invest-calls.md) — Accepted | D1–10: internal-tier calls, server verdict, entry/exit/sizing/placement, research, order approval, scores and data limits | core: calls.rs, tally.rs, charter.rs; Invest 0035/0037/0038 and invest-ai/invest-bot handlers | S/T; G | Verify negative external REST/tool/export/write access, fresh tier, actual migrations, evidence/scoring, no broker execution and no money autonomy; legal gate. |

## Critical acceptance controls (individual IDs)

The following controls have more granular test/implementation traces.
Statuses are deliberately scoped to evidence that exists.

| Control | Binding source / scope | Enforcement location and observed evidence | Test / actual result | Required closure |
|---|---|---|---|---|
| MEM-01 | 0001 D4, 0002 D3: explicit confirmation, consent and eligibility | memory.rs, assistant_context; Invest and Wellness consent-scoped views; memory.rs tests for draft and carried copy | Test source present; no complete Rust/PG run | Owner, confirmed, consent, expiry, review, tombstone negative cases across every retrieval path |
| MEM-02 | 0001 D4, 0002: withdrawal cannot be silently undone | Invest 0040 merged; Wellness equivalent prepared but inaccessible; memory.rs reapply_unsent corrected | 4/4 isolated confirmation SQL checks, full product tests blocked | Run actual Invest and Wellness RPC replay tests, Rust pending overlay test; apply Wellness forward migration with authorized maintainer |
| MEM-03 | 0001 D2/D4: local persistence and outbox integrity | memory.rs transactions for create, edit, confirm, withdrawal, scope changes, deletion and acknowledgement | 3/3 minimal cleanup SQL cases; actual Rust injection tests present/unrun | Run all Rust memory tests, both binding surfaces and crash/restart sync fixtures |
| MEM-04 | 0001 D4: stale grant, global withdrawal | Proposed epoch/revision/receipt contract; direct insert and old mirror paths identified | 12/12 Node reference and 10/10 SQLite reference; not production | Decide cutover and old-client compatibility; implement clients + both backends; real concurrent PG and RLS |
| AI-01 | 0001 D5, 0018 D1/D10: off state and gateway | brain.rs pick_brain tests, earlier product route source | Static only; live route status unverified | Prove hosted off and server route denial across products; explicit activation only |
| AI-02 | 0018 D4, 0003, 0014: safety before model | safety.rs a_crisis_turn_never_reaches_a_model; voice.rs safety reply source test | Test source; unrun | Verify crisis path on each product for local, own and server routes, no paid/speech dependency |
| AI-03 | 0018 D5, 0014 D2: endpoint-bound keys | brain.rs, model_api.rs, http.rs new_own; native redirect test | Rust unrun; prior Node Fetch primitive only | Native 301/302/303/307/308, browser worker integration, scheme/origin, key/content isolation, no hidden fallback |
| AI-04 | 0018 D6/D9: local conversations and private data | assistant.rs, memory.rs, product facades, public model store contract | Static paths; test source partial | Export, wipe, never sync local/own threads; cross-product negative tests and public weights only |
| ORG-01 | 0034 D2/D8: action and organization ceiling | agent.rs caps_from_synced, cap_of, hr_actions.rs; per-product ceiling migrations | Validation 0256 passed for membership revocation/stale assistant state; broader ceiling evidence unrun | Missing/malformed and valid empty policy; current tenant/actor checks and direct server bypass |
| ORG-02 | 0020/0022/0023/0024: organization authorization | Product _shared/auth.ts, role/module source and RLS | Validation 0256 passed for revoked membership, stale queue/cache and the expired-consultant local boundary; server authorization not exercised | Tenant switch, grouped action and server-owned verdict |
| JOB-01 | 0026 D9, 0034 Careers amendment: fresh consent/cap | HR 0264 reserve_candidate_submission; candidate-job-agent index.ts | SQL and concurrency fixture written, unrun | Local migrated DB two sessions at cap 1, revoke during scan, lookup failure, privilege denial |
| JOB-02 | Same: exact destination/no duplicate | HR 0264 board_slug, provenance guard, reservation; handler | Test source unrun | Wrong/removed board, legacy row, duplicate manual/auto claim, client tampering, multiple board collision |
| JOB-03 | Same: accurate delivery and reconciliation | HR 0264 settle_candidate_submission; submission-outcome.ts | Actual pure helper 3/3 groups, strict tsc passed; SQL/Deno unrun | Atomic settlement rollback, network ambiguity, stuck reservation UI/reconciliation, fake ATS only, no real submission |
| VOICE-01 | 0003, 0004 approved voice choices, 0014 safety | voice.rs; Wellness portal-voice handler; safety-mark contract | Static/T, server authorization gate open | Trusted safety/consent authorization before generated server speech; no June activation or weakening offline safety |
| INV-01 | 0036 D1–2/D8: internal tier and no autonomous money | Invest 0037/0038, invest-ai/invest-bot; calls.rs | Static/T; merged deploy job failed | Apply verified migration in test, external REST/tool/read/write/export denial; real tier revocation, no broker execution |
| SHELF-01 | 0028 D2–3/D5, 0029 D3–6: E2EE, recovery and reconstruction | shelf_crypt.rs, shelf_pack.rs, shelf_transform.rs | Test source only | Authenticated tamper, two libraries isolated, second-device recovery, PNG opt-in, metadata bounds, actual native builds |
| WEB-01 | 0008 D4–6 and 0032 proposal | packages/dutiva_web; browser-vault gate; isolated own_fetch_worker.js | Browser integration not run; proposal only | Cold and live-tab distinction, worker lock/eviction, redirect-safe transport, authorized Chromium/WebKit and physical authenticator |
| BUILD-01 | 0031 D1–6, 0019 D5 | core facades, feature checker, product surface checker, bridge and UniFFI | Paths present; post-merge core-exports/assistant-parity failed quota | Run per-product build/negative exports, no preview leak, generated bindings, platform release guards |

## Executed evidence after merge

Locally reran the exact previously prepared files. Six SHA-256 hashes
matched the files retrieved from merged platform and HR commits.
Node 22.16.0, Python standard library, local TypeScript compiler.
No live credentials, endpoints, production records or real ATS
submissions. Results:

| Test | Source | Result |
|---|---|---|
| Consent reference | ../../tool/round7-prototypes/consent-contract.test.mjs | 12/12 passed |
| SQLite versioned reference | ../../tool/round8-prototypes/consent_sqlite_test.py | 10/10 passed |
| Confirmation overlay SQL | ../../tool/round9-prototypes/confirm_replay_sql.py | 4/4 passed |
| Cleanup SQL fixture | ../../tool/round10-prototypes/memory_cleanup_sql.py | 3/3 passed |
| HR actual submission outcome helper | scripts/test-candidate-submission-outcome.mjs + submission-outcome.ts in pinned HR | 3/3 groups passed; strict TypeScript check passed |

32 passed cases/groups includes defect reproduction; not 32 product
acceptance tests. Hashes and commands are in the round 7–10 reports.
Inspected current Rust test names for memory, brain, http, agent, safety,
voice, community, shelf_crypt, shelf_pack, row_sync, careers and calls.
Examples include a_pending_confirmation_never_overrides_pulled_revocation,
failed_ack_cleanup_retains_pending_delete_and_tombstone,
own_requests_return_redirect_without_contacting_target,
with_the_cloud_off_every_assistant_thinks_on_the_device,
a_crisis_turn_never_reaches_a_model,
a_safety_reply_is_recorded_or_read_by_the_platform_never_generated,
auto_submit_runs_only_on_consent_within_its_limit_and_is_withdrawn.
Their presence is not an executed result. Rust, Dart, Flutter,
PostgreSQL and Deno executables remain unavailable here.

## Actual post-merge pipelines

| Repository | Pipeline | Required failures |
|---|---|---|
| Platform | [3165633068](https://gitlab.com/martin.constantineau/dutiva-platform/-/pipelines/3165633068) | build-tool, core-exports, wording, assistant-parity, voice-builds, adr-links |
| Invest | [3165633393](https://gitlab.com/dutiva-canada/invest/-/pipelines/3165633393) | check, test:rls, deploy:supabase, deploy:vercel |
| HR | [3165633695](https://gitlab.com/dutiva-canada/hr/-/pipelines/3165633695) | candidate-submission-outcome |

All listed jobs failed with ci_quota_exceeded; optional jobs also failed.
Do not equate merge success with tests or deployments. Invest's two
deployment jobs failed in the inspected pipeline. No independent live
deployment verification. Wellness repository branch creation remains
403; matching SQL and test are in the merged platform's
round-5-wellness-proposed directory, not in Wellness's main.

## Closure order

1. **P0:** Restore runner capacity and run the required main-commit gates.
   Before retrying deployment pipelines, review their deploy stages and
   environment, run tests in a disposable environment, then authorize
   production deployment separately. Obtain the actual failed-job logs
   after real execution and correct failures. Do not bypass quota by
   lowering required checks.
2. **P0:** Wellness maintainer applies matching reviewed confirmation
   correction with local SQL tests. Verify actual deployed schema and
   rollout ordering in Invest/Wellness; platform local overlay depends
   on server replay safety.
3. **P0:** Verify HR 0264 and candidate-agent tests with a disposable
   DB, real concurrent sessions, generated DB types and fake ATS.
   Verify legacy board restrictions and localized uncertain-outcome UI.
4. **P1:** Decide unresolved founder policies (direct own external and
   platform speech routes; HR/Careers identity; Canadian consent and
   embedding scope; stale create/confirmation and versioned consent
   cutover; Press memory exception; irreversible Library deletion;
   organization freshness; proposed ADR statuses). This report does
   not approve any of them.
5. **P1:** Coordinated implementation and runtime verification of
   versioned consent, browser transport, fresh organization authority,
   trusted speech authorization.
6. **P2:** Expand each grouped ADR row into clause-level requirements
   with exact source symbols, test names, environment, commit and actual
   result; obtain independent release and applicable privacy/legal
   review. Re-evaluate evidence whenever an ADR or relevant code changes.

## ADR revision inventory

The companion [snapshot](adr-compliance-snapshot.json) records all 36
ADR paths and Git blob ids from the baseline. It is a drift inventory,
not a test or security certificate. New or changed ADRs require
traceability review before refreshing the snapshot. No application code,
configuration or production deployment was changed by this documentation pass.
