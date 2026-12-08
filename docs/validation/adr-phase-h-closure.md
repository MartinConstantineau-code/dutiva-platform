# Architectural acceptance closure — phase H, 2026-12-08

Status: **incomplete; no production certification**. This is an independent
follow-up to [the final acceptance matrix](adr-final-acceptance.md), not
a new ADR or proof that its reported test runs were reproduced.

## Repository evidence checked directly

Baseline platform main: `81c5a5a11162830d11f125cbfdacd73a713e768c`
(merge of phase G acceptance evidence). All 36 ADR files were retrieved
at this immutable ref. All 359 matrix IDs and cited first-line excerpts
match the source lines; 262 are classified binding in the baseline.
This is mechanical traceability, not independent semantic classification.
The counts remain 54 locally verified, 189 partial, 17 operational
partial, 2 unverified, 97 non-applicable. No statuses promoted.

| Project | Observed main / pipeline | Actual job evidence |
|---|---|---|
| Platform | 81c5a5a11162830d11f125cbfdacd73a713e768c / 3167808165 | All eight jobs failed ci_quota_exceeded, six required |
| Wellness | 77526462b4f0e2366e24376102ae537b066fcb3e9b475fe9bc47406bd2b0f65d / 3167762253 | check, test:db and both security jobs quota-blocked |
| Invest | c19840fe652a53c6341a03e709f559468f0b25bcb523ee865846e2a4fe1b4eda / 3166584714 | check, test:rls, two deploy and two security jobs quota-blocked |
| HR | 87bc7b527c1849454025eaf08d99faa5c82db8de4ae46de10bd806bea2494e59 / 3167620714 | candidate-submission-outcome and both security jobs quota-blocked |
| Ops | 3577032bae29dd727b7bec12228a0e0158459f3a40bb3f3ffa96afe2323ca7b4 / 3167453938 | Overall success but BOTH jobs (optional secret detection and SAST) quota-blocked; no passing security job |
| Press, Sentinel, Library | Named paths returned 404 to this connector | Access or repository existence unresolved; no independent verification |

Do not rerun Invest's deploy-bearing main pipeline merely to obtain test
evidence. Inspect rules and execute test-only isolated jobs on an
authorized non-production runner. The local environment cannot resolve
GitLab DNS; Rust, Flutter/Dart, PostgreSQL, Deno and Docker are unavailable.
No full repository gates or reported implementation tests rerun here.

## Classification and scope defects

- ADR-0025-L49 mixes the continuing one-site policy with the explicitly
  superseded separate repository. L55 mixes continuing static generation
  with interactive exceptions, L61 mixes shared design with superseded
  copied tokens. Split the obligations against ADR-0025 current reading
  and ADR-0027 decisions; do not test the historic topology as binding.
- ADR-0028-L310/L312 are founder ratifications of decisions 11/10, not
  additional independent obligations. Keep anchor links, deduplicate in
  the atomic register. Both substantive storage and quota obligations
  remain open; L170/L184 being partial does not establish them.
- ADR-0001-L131 is a compound decision. Individually track architectural
  authorization, external gateway, credentials, zero retention/no
  training, local memory embeddings, consent and notices, cost controls,
  evaluations and operational hosted-AI disablement.
- ADR-0004 approved amendments, ADR-0009/0013 founder-selected mechanics
  and proposed ADR text need clause-level provenance before reclassification.
  ADR-0011's accepted safety rule is not invalidated by ADR-0006 being
  proposed. Do not treat a proposal's every sentence as binding.
- The reported 54 PASS rows often reference whole suites, not particular
  assertions. Recheck each before upgrading to atomic acceptance. No
  blanket promotion or downgrade of an entire ADR.

## Engineering closure queue (not completed)

| Priority / source | Required executable evidence | Exit / dependency |
|---|---|---|
| P0 ADR-0001/0002 memory | Replay old positive consent after withdrawal, stale epoch, duplicate op receipt, tombstone, offline retry, cross-owner/product denial through actual client/server path; verify pending vs confirmed UI | Core plus Wellness/Invest disposable DB and actual sync harness; no remote success before ack |
| P0 ADR-0001/0018 inference | Local/in-service/external route distinction; disabled hosted routes never dispatched; crisis no model; explicit eligible consent; external endpoint/credential isolation; verify logs contain no content | Product-specific handlers, mocked upstream and actual browser/native transport; legal approval before provider activation |
| P0 ADR-0034 organization | Revoked roles, wrong actor/tenant/module, stale/modified proposals, ceiling, expiry, replay, concurrency and partial external side-effect failure | HR/Press/Ops/Sentinel actual RPC and handler execution; no unauthorized sends; access required |
| P0 ADR-0003/0014 voice | Mismatched text/voice/owner/route digest, expiry/replay, revocation race, provider disabled, fixed crisis output, no audio retention | Real handler and disposable SQL; distinguish speech consent from memory consent; no June activation |
| P0 ADR-0028 Library | Exact quota boundary, concurrent reservations, retries, dedup physical accounting, owner isolation, orphan cleanup, encrypted metadata, upload resume, second-device recovery and erasure | Local backend repo and approved build order; mock S3 cannot establish Canadian live residency |
| P1 ADR-0008/0017/0031 | Per-product actual browser/native build and export isolation, parity, PWA origin, keyboard/accessibility, English/French and two themes | Full product gate plus physical/emulator evidence; no app release until gates pass |
| P1 ADR-0029/0030 | Library reconstruction and opted-in PNG pixel equivalence; same-library-only dedup; pinned public model hash, no private state in shared store | Real JXL suite and device matrix; no generalized compression claims |
| P1 ADR-0020/0026/0036 | HR/Careers parity, role and candidate isolation, reservation/settlement races; Invest internal-tier server verdict, no trading execution | Actual product integration and cutover evidence; no live submissions or transactions |
| P1 ADR-0025/0027/0033 | Current site topology, factual pricing/availability claims, product origin and redirect contract, HR entitlement authority | Static fixtures and separate authorized deployment smoke checks |

## Founder / privacy decision register

| Decision | Current safe boundary | Required action |
|---|---|---|
| ADR-0034 Press memory (amendment, lines 188–193) | Explicit confirmation; recorded review-queue exception unresolved | Founder ratify strict rule or define narrowly scoped exception with consent, audit, undo and tests |
| ADR-0001 lines 133–163, 254–263 | In-service/self-hosted inference authorized, not fallback-only; hosted AI off until enabled; Canadian residency not consent | Privacy/legal approval of named processors, consent, embedding scope, direct own-cloud and platform speech exceptions; separate activation |
| ADR-0002/0026/0035 | HR/Careers bounded exception, no other shared identity; federation proposed | Founder resolve boundary only if changing existing exception; privacy review before any federation |
| ADR-0003/0014 voice | Existing trusted permit; June and locally authored generated server speech deferred | Decide speech-specific consent generation and lawful routes before changes |
| ADR-0028/0029 | Web-first decision does not close native playback gate; Library synced provider and 5 GB remain accepted | Provide backend repository and reconcile remaining build order; provider contract and legal review before activation |
| ADR-0034 local autonomy | Server cannot independently attest a device-local setting | Record trust boundary, retain independent server authority for server mutations |
| Proposed ADRs | No implicit acceptance | Individual founder review, do not widen implementation authority |

## Separate release gates

1. Restore non-production runner capacity; run actual gates on each final
   merged commit, retain logs, environment versions and assertion IDs.
2. Verify migration upgrade/rollback/recovery on synthetic copies,
   deployment manifest and permissions; no live migrations authorized.
3. Obtain separate privacy/legal review and approved provider notices,
   data-residency configuration and consent text. No live processor tests
   with member content.
4. Measure physical-device playback/model performance, browser matrix and
   accessibility; confirm actual parity before store submissions.
5. Obtain release authorization; verify deployed revision, host headers,
   routing, migrations, functions and provider toggles using synthetic
   accounts. Record rollback and smoke-test outcomes. No production claim
   until all applicable gates are closed.

No implementation controls, release settings, production data or
provider activations were changed in this phase. The queue is a
prioritization for subsequent atomic work, not a claim all 262 binding
anchors have been semantically investigated. The Library Devin brief
was corrected to reflect accepted ADR-0029 and the actual fallback
language without authorizing a provider change.