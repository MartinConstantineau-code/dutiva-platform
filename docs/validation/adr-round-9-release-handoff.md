# Round 9 — replay and ambiguous delivery integrity; release handoff

Baseline: platform !134 head 3962dbad9d9536eccde73e5d40aec1e1be8ac9bf;
HR !10 head 750895b69ccda23ea151cbb522caf674313a7a608a616f329b627f4c8fb2191c.
No new merge request or source branch. Changes extend existing draft
reviews. No production deployment, actual application, live database
access, configuration change or migration application.

## R9-01 — Local confirmation overlay could undo a pulled withdrawal

The earlier server migration made repeated confirmation a no-op, but
the platform's `core/dutiva-core/src/memory.rs` function
`reapply_unsent` still replayed queued Confirm after pulling the
server row using coalesce on confirmed_at and assistant_consent_at.
For an already-confirmed, subsequently withdrawn row, the local
overlay restored the consent timestamp. This is a concrete local
eligibility bug in addition to the original backend replay.

Candidate correction (commit 0d7dabc8bf222281f2a5fec7c4b0c6e5bca2c9a9):
the overlay performs initial confirmation only if confirmed_at IS NULL
and deleted_at IS NULL. Already-confirmed server state is preserved.
New Rust test `a_pending_confirmation_never_overrides_pulled_revocation`
covers a queued local confirmation, a pull of an unconfirmed draft,
and a later pull of the confirmed but withdrawn row; context must
exclude it. The queued operation remains and requires the matching
server replay-safe migration before end-to-end closure.

Executed isolated SQLite reproduction:
[confirm_replay_sql.py](../../tool/round9-prototypes/confirm_replay_sql.py).
Run `python3 tool/round9-prototypes/confirm_replay_sql.py`.
The old SQL reproduces the bug; the new SQL, transcribed from the
committed statement, passes four cases: confirmed/withdrawn,
unconfirmed, already consented, and tombstone. This executes the
statements on a minimal synthetic schema, not Rust, full pull/outbox
logic or a deployed database. The new Rust test remains unexecuted.
The separate stale explicit consent(on), stale initial confirmation,
rejected withdrawal and global server epoch issues remain unresolved.

## R9-02 — Careers must not interpret ambiguous delivery as a failure

HR !10's reservation correctly blocks another server send, but its
earlier handler mapped network errors and non-success HTTP responses
to failed or manual_required and retained upstream response/error text.
A response may be lost after an employer receives an application.
A failed/manual status could encourage a duplicate manual application.

Candidate correction (HR commit
e4322dea060e7efec43f94dfe97c36beeade3fa03df1a6615b75b449bd7a64c8):
[HR !10](https://gitlab.com/dutiva-canada/hr/-/merge_requests/10)
adds a pure `submission-outcome.ts` helper. Its internal unconfirmed
outcome never enters the SQL settlement status enum. Both automatic
and manual handlers leave the reserved application queued and avoid
settlement when an external send is unconfirmed; manual path returns
503 with submission_outcome_unconfirmed. The helper calls the supplied
send function once, does not retain response bodies or exception text
that could echo candidate data, and preserves the existing 2xx
acceptance interpretation. Manual-only routes that have not sent
anything still return manual_required. No automatic retry or actual
external submission was performed.

Conservative choice requiring review: all non-2xx results after
dispatch are treated as unconfirmed, including 4xx that may actually
be definitive rejections. A provider-specific verified rejection
contract could later distinguish those. Current queued UI does not
necessarily distinguish a legacy unclaimed package from an in-flight
or uncertain claimed one; the server denies duplicate claims, but
operator/candidate reconciliation and localized UI must be completed
before release. Dropping response bodies reduces retained private
content but also removes a possible provider receipt; if a verified
receipt is necessary, define minimal safe fields and retention.
No change to user consent, daily cap or auto-send scope is implied.

Executed local Node tests of the actual pure helper, using synthetic
Response objects and injected exceptions (no network):
`node --experimental-strip-types --test scripts/test-candidate-submission-outcome.mjs`.
Three test groups passed: 2xx, 11 non-2xx codes and two exception cases.
Strict TypeScript check of the helper passed with ES2022 and DOM libs.
GitLab file hashes match the executed files:
- helper: d41903f57a4a92a9cdec0d2b8856bada609e28bea4ad6d044ed850c825fe28dc
- test: 0f5f25f68f4a4df055e64353a62d7b9e466a01e532dd9b13ab76b208a210ac86

The full Deno edge handler, real ATS integration, SQL privileges,
settlement transaction and two-session contention tests are not
executed. Use a fake ATS only for integration tests.

## Verification rerun

The existing proposed consent fixtures from rounds 7 and 8 were
rerun: 12/12 Node model tests and 10/10 SQLite reference tests passed.
Hashes remain those in the round 8 report. Together with the new
four isolated statement checks and three HR helper test groups,
29 test cases/groups passed in this round, plus reproduction of the
old defect and strict typecheck of the new pure TypeScript helper.
These are explicitly scoped to local reference/query/helper tests,
not complete product, Rust, Deno, or PostgreSQL tests.

## Merge readiness and concrete release handoff

At the start of this round:
- Platform !131: pipeline 3165447796 failed required browser-vault
  with ci_quota_exceeded; optional voice jobs also failed.
- Platform !134: pipeline 3165463565 reported success; returned job
  list contained only failed optional voice jobs. Required code test
  coverage is not established.
- Invest !16: pipeline 3165293631 failed required check and test:rls
  because of ci_quota_exceeded.
- HR !10: pipeline 3165426859 reported success but both returned
  security jobs failed with ci_quota_exceeded and allow_failure.
  Subsequent draft commits require fresh validation.
No CI requirement weakened, waived or bypassed. No change to MR
target, approval rules or production settings.

To avoid spending repeated rounds rediscovering unchanged blockers,
use the following gate order:

| Owner / location | Required action | Evidence for closure |
|---|---|---|
| Platform maintainer / authorized WSL runner | Provision existing dutiva-local runner and set DUTIVA_LOCAL_RUNNER=1 only when functional; or restore shared CI quota. Run !131 docs check and browser-vault test. | Actual successful required jobs, including adr-links; review docs diff before merge. |
| Invest maintainer | Run !16 forward migration and RLS regression suite on disposable migrated PostgreSQL. | Confirm/revoke/replay, owner isolation, tombstone and global revoke regressions passing. |
| Wellness maintainer | Grant authorized write access or apply reviewed round-5 proposed patch to current Wellness source, then run its actual DB tests. | Product MR and successful synthetic SQL tests; no live patch until approved. |
| HR maintainer | Run migration 0264, sequential SQL test, two-session concurrency script, Node helper tests, actual edge checks and fake-ATS integration. Regenerate both database types. | Fresh consent, cap=1 contention, provenance, uncertain outcome, duplicate claim, rollback and privileges proven. |
| Platform maintainer | After !131 is merged, retarget !134 to main and review its combined diff. Run tool/gates.sh --quick and product/target-specific Rust and browser checks, then full release gates as applicable. | Actual compilation and regression tests including local replay, outbox atomicity, redirects and organization ceilings. |
| Founder / architecture review | Decide unresolved policy and cutover choices from rounds 4–8. | Accepted decision record before activating versioned consent, browser transport, voice or org-revocation changes. |

The repository documents `tool/gates.sh --rust`, `--dart` and
`--quick`, with full local gates using installed toolchains. Do not
infer success when a feature gate is skipped; inspect actual logs.
Local environment still lacks rustc, cargo, psql, postgres, Deno and
Dart. Chromium browser-worker test was blocked in earlier rounds;
no browser result claimed here. Wellness write permission remains
unavailable as last verified in round 8. No claim that the current
stack is ready to merge.

## Stop conditions for additional untested remediation

The full versioned consent protocol (all direct insert/mirror paths,
old-client migration and receipts), fresh organization action
authorization, safe browser own-provider integration and trusted
server voice authorization remain outstanding. Their proposed
contracts are not accepted by this report. Prioritize obtaining
the executable product test environment and explicit policy
decisions rather than expanding untested branches. All four
outstanding MRs remain under review.
