# Round 10 — deletion acknowledgement integrity and explicit test gates

Baseline: platform !134 head ddca22b53138efb685260227b226a9ec196900e9;
HR !10 head e4322dea060e7efec43f94dfe97c36beeade3fa03df1a6615b75b449bd7a64c8.
This round extends existing drafts, without another branch or MR.
No production deployment, live data access or migration application.

## R10-01 — Atomic synchronization cleanup

Source trace: core/dutiva-core/src/api.rs push_memories marks an operation
attempted before dispatch, then invokes memory_op_done or
memory_op_rejected. In memory.rs the acknowledgement of a deletion
removed the outbox entry and then removed the local tombstone in
separate writes. Likewise, a memory_deleted rejection cleared the
entire memory queue and then deleted the local row in separate writes.
An interrupted or failed second write can therefore leave an orphaned
tombstone or a stale local row with its queue lost.

Candidate fix: [platform commit bc4af7f7](https://gitlab.com/martin.constantineau/dutiva-platform/-/commit/bc4af7f738a3815c08bf21d74fd18f9d1b4f20bf)
wraps acknowledgement cleanup and the memory_deleted rejection cleanup
in transactions. No new sync wire contract, eligibility or deletion
policy. Added Rust failure-injection tests for a failed second delete
followed by successful retry, preserving the complete outbox until
cleanup succeeds. These Rust tests are not executed.

Executed [minimal SQLite fixture](../../tool/round10-prototypes/memory_cleanup_sql.py)
using the same DELETE statements and transaction ordering.
All three tests passed: old nontransactional loss reproduced, delete
acknowledgement rollback/retry, remote tombstone rollback/retry. This
does not exercise actual Rust transaction ownership, production
schema, remote idempotence or crash recovery under the real transport.

Existing server rejection of explicit withdrawal, consent-bearing
create and stale grants remain open protocol concerns. Do not imply
global revocation is complete from this cleanup correction.

## R10-02 — Functional Careers check in CI

Previously HR's GitLab pipeline consisted of SAST and secret detection;
both returned quota failures marked allow_failure. A success summary
did not indicate a functional submission regression test ran.

[HR commit 81ece934](https://gitlab.com/dutiva-canada/hr/-/commit/81ece934830c3a8c843c36553c62f1abf4ad889961fc1f85a2f1adc2826ef3d1)
adds an explicit non-optional candidate-submission-outcome job using
Node 22.16.0 and the actual pure helper's built-in test suite. No
existing security gate removed. The image version matches the local
execution environment and the repository's supported Node versions.
No dependencies or production credentials are needed. This does not
replace Deno edge checking, PostgreSQL migration tests, generated
types, two-session contention or fake-ATS integration.

## Local verification executed this round

| Suite | Passed |
|---|---:|
| Proposed consent Node reference | 12/12 |
| Transactional consent SQLite reference | 10/10 |
| Confirmation overlay SQL checks | 4/4 |
| Actual Careers pure helper | 3/3 groups |
| New deletion-cleanup SQL fixture | 3/3 (includes old-defect reproduction) |

32 test cases/groups passed, including the deliberate reproduction of
the old nontransactional cleanup defect. Strict TypeScript check of
the Careers helper passed. Prior reference and helper fixtures were
rerun from their previously hash-verified local copies. The new
fixture's local SHA-256:
01787f9e76088d321b3fadc700bd609c351a96a6b5563633ede7c7fe4f7e8939.

Reproduce on an authorized local machine from platform root:

```sh
node --test tool/round7-prototypes/consent-contract.test.mjs
python3 tool/round8-prototypes/consent_sqlite_test.py
python3 tool/round9-prototypes/confirm_replay_sql.py
python3 tool/round10-prototypes/memory_cleanup_sql.py
```

From HR root:

```sh
node --experimental-strip-types --test scripts/test-candidate-submission-outcome.mjs
```

## Merge readiness

At round start platform !131 still failed required browser-vault on
ci_quota_exceeded; Invest !16 still failed required check and test:rls.
Platform !134 and HR !10 had success summaries with only failed
optional jobs returned in the job lists. The new commits require fresh
pipeline review. Do not bypass any failed or missing gate.

This environment still has no Rust/Cargo, PostgreSQL, Deno or Dart
toolchains. No authorization to change CI quota, configure a runner,
or change product project access has been given. The four MRs stay
under review; see [round 9 release handoff](adr-round-9-release-handoff.md)
for actual deployment and approval prerequisites. The remaining
full consent versioning, browser worker integration, current
organization authorization and trusted voice authorization are
not implemented or accepted by these corrections. The test
fixture and the new CI job are limited additions rather than
expanding those untested architectural designs.
