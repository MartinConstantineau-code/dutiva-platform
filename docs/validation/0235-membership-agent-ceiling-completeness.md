# Validation 0235: organization ceilings arrive with memberships

## Defect

Ops and Sentinel read every organization id from the door's aggregated
memberships RPC, then read the matching `organizations.agent_ceiling` rows
through one dependent PostgREST `id=in(...)` collection request. The backend
configures PostgREST `max_rows` at 1,000. At 1,001 memberships that dependent
read was truncated. The core did not detect the missing rows: an organization
with no previously synced ceiling failed closed to every kind off, while a
previously synced permissive ceiling could remain stale after the server
tightened it.

## Reproducible failure

The regression fixture seeds 1,001 synthetic organizations for the member and
models PostgREST's 1,000-row collection cap. Before the correction, both Ops
and Sentinel lost exactly one organization's ceiling evidence:
`/home/ubuntu/org-ceiling-prefix.log`, SHA-256
`61f0ff191773665bf059c2ae2bfa2b91c1806a1422dad5604a20c5dd59d8e359`, rc101,
2 failed/0 passed.

Disposable PostgreSQL/PostgREST independently reproduced the defect through
JWT/RLS and the migrated schemas. Ops lost 501 ceiling rows under the harness's
500-row dependent-read cap (`/home/ubuntu/org-ceiling-ops-live-prefix.log`,
SHA-256 `816cef0260daa1cfbbba855b557323a941b529751d98b3574dd3a842b0113cf3`,
rc1). Sentinel lost one ceiling row under the configured 1,000-row cap
(`/home/ubuntu/org-ceiling-sentinel-live-prefix.log`, SHA-256
`e6ce5357e91720541cec84cdb9a446388713f19a70c06f26f11f7e9953938841`, rc1).

## Root cause

The memberships RPC is one aggregated JSON value and is not row-cap truncated,
but it did not carry `agent_ceiling`. The core therefore used a separate
bounded collection read as though it were complete and never compared the
returned id set with the membership id set.

## Correction

The Ops and Sentinel memberships RPCs now carry each organization's checked
`agent_ceiling` in the same aggregated row as the membership, mirroring Press.
Ops keeps an expired member's ceiling redacted to `{}` in the same way it
redacts the organization profile. The core stores that evidence while reading
memberships and no longer makes the capped dependent `organizations` read.
Missing or malformed ceiling evidence still fails closed through the existing
`caps_from_synced` rule.

## Regression and integration evidence

Focused corrected regression evidence:
`/home/ubuntu/org-ceiling-focused.log`, SHA-256
`ddfe480bd7593a11d7723e7616adc4c8b67131d8ba4c9ce4cf847e0addba6c9a`, rc0:
both independent Ops and Sentinel regressions pass. Each requires all 1,001
membership ceilings and proof that no dependent `organizations` read remains.

Transferred focused regression evidence:
`/home/ubuntu/org-ceiling-focused-main.log`, SHA-256
`ec68b46415222e282e04483f2292b8811a0476a25469e425ac2373fde3860649`, rc0,
2/2 regressions. An initial transfer check omitted the required Ops/Sentinel
feature selection and ran zero matching tests; it is preserved as
`/home/ubuntu/org-ceiling-focused-main-invalid-features.log`, SHA-256
`c6b9ef3f623f58d5c286ef4e2cc3efde769ad42600f8ba1a10505b5a7c4882dc`, and is
not product evidence.

Corrected Ops disposable PostgreSQL/PostgREST integration:
`/home/ubuntu/org-ceiling-ops-live.log`, SHA-256
`52323ed2034ca376827cea4ebe0063ae5d029ba551f607778adc54c65fd6c321`, rc0.
The real public Ops core retained all 1,001 memberships with zero missing
ceilings and made zero dependent organization-ceiling reads. The same harness
kept its existing notification and invitation paging evidence green. Before the
correction, `/home/ubuntu/org-ceiling-ops-live-prefix.log`, SHA-256
`816cef0260daa1cfbbba855b557323a941b529751d98b3574dd3a842b0113cf3`, rc1,
retained all 1,001 memberships but lost 501 ceilings through the harness's
500-row capped dependent read.

Static-contract evidence:
`/home/ubuntu/org-ceiling-static.log`, SHA-256
`ddeed257cff7ddb5493805435a379335949939c76dd2998e9ac2ffc21e1736f3`, rc0,
78/78 tests.

Transferred static-contract evidence:
`/home/ubuntu/org-ceiling-static-main.log`, SHA-256
`8842574f94447c61e43d803f07e73a4e15dbefbe65ea0a829617e3ebe0623b33`, rc0,
78/78 tests. Transfer exposed one stale copied expectation about the already
closed Sentinel invitation validation wording; the static expectation was
synchronized to the final validation document before this passing run. No
product assertion was weakened.

Corrected Sentinel disposable PostgreSQL/PostgREST integration:
`/home/ubuntu/org-ceiling-sentinel-live.log`, SHA-256
`184e3a1ae3f0f0f19968521d3f776c45bb71de3e9646077e688f1bf1f351a56d`, rc0.
The direct capped organization fixture returned 1,000 of 1,001 rows, while the
corrected real Sentinel core retained all 1,001 memberships with zero missing
ceilings and made zero dependent organization-ceiling reads.

Mutation evidence:
`/home/ubuntu/org-ceiling-mutations.log`, SHA-256
`8e617af69290124a835a28a27462f491167ed8cfbfea657848b08415e84efa78`, rc0:
4/4 compile-valid product mutations were detected, corrected controls passed,
and both edited Rust files were restored byte-exactly. The mutations separately
removed Ops ceiling storage, removed Sentinel ceiling storage and replaced each
product's synchronized ceiling evidence with null.

Migration-contract evidence:
`/home/ubuntu/org-ceiling-ops-migration-contract.log`, SHA-256
`555285f2b4bade8b6a932e1db8809bb34b8dd2ae9095257da5093cdbe51cda59`, rc0;
`/home/ubuntu/org-ceiling-sentinel-migration-contract.log`, SHA-256
`266a7c036c3ed2594b753d1372fa52414311b74bc66ddfc1a46dcd7d74ca135f`, rc0.
Transferred migration-contract evidence:
`/home/ubuntu/org-ceiling-ops-migration-contract-main.log`, SHA-256
`7791fe1ffa4cbb6fd89eabcda67f192cf5c18d6033e95e5e195b5dda6c1e357d`, rc0;
`/home/ubuntu/org-ceiling-sentinel-migration-contract-main.log`, SHA-256
`90e8ea111bdbed3811b217f5f29fb3e8030a231b25112e344580cfb4a52b3509`, rc0.
The first Sentinel contract run exposed one validation-fixture defect:
`sentinel_test.sql` did not yet apply migration 0071. The fixture was
corrected, and the final contract passes. No product assertion was weakened.

Documentation validation:
`/home/ubuntu/org-ceiling-docs.log`, SHA-256
`6e90175ef1dd2af009a69c6d95583f2d5a50462a7ec1268e2fd0e2dad2e1e084`, rc0,
400 Markdown files clean.

Transferred documentation validation:
`/home/ubuntu/org-ceiling-docs-main.log`, SHA-256
`6e90175ef1dd2af009a69c6d95583f2d5a50462a7ec1268e2fd0e2dad2e1e084`, rc0,
400 Markdown files clean.

Strict Rust evidence:
`/home/ubuntu/org-ceiling-rust-strict.log`, SHA-256
`5f8bc440834db589af64e05b50eb19c63615035ae2b13597215898de7f25bef4`, rc0:
`cargo fmt --all --check`, `cargo clippy --workspace --all-targets -- -D warnings`
and `cargo test --workspace` pass; 1,268 first-library tests pass and 15 are
ignored environment/live drills. The first strict attempt exposed only missing
Rust formatting in the new regression fixtures; formatting was corrected before
the final run, and no product assertion was weakened.

Transferred strict Rust evidence:
`/home/ubuntu/org-ceiling-rust-strict-main.log`, SHA-256
`59b500a6e2cc4dd5c141dfce0e5d6169b748ce25483735e37f1ed2bcb22504fe`, rc0:
`fmt_rc:0`, `clippy_rc:0`, `test_rc:0`; 1,268 first-library tests pass and 15
are ignored environment/live drills.

Canonical full gates:
`/home/ubuntu/0235-gates-main.log`, SHA-256
`922fa8e5e1f10579abab683c5cce415b9f57a96daeb36d3ea460a68945bd36c0`, rc0,
ending `== all gates passed` after the complete required Rust, Flutter,
dependency-security, WASM, binding, browser-matrix, filesystem, migration,
static-contract and native-linux runtime sequence.

Controlled pipeline:
[3243506205](https://gitlab.com/martin.constantineau/dutiva-platform/-/pipelines/3243506205),
39/39 executable jobs passed; manual `voice-tuning` and `voice-local` were not
run. The first attempt hit the expected shared-runner quota refusal, was
retried on the ephemeral runner, and the runner was paused/inactivated after
the successful run.

Issue evidence: posted on
[issue #3](https://gitlab.com/martin.constantineau/dutiva-platform/-/issues/3#note_4567968997).

## Boundary

This validation covers only organization-ceiling transport in the Ops and
Sentinel door reads. It does not change ceiling semantics, assistant proposal
authorization, organization membership/role reach, expiration rules, managed
device execution, hosted inference, encryption or cross-product isolation; does
not deploy a migration; and does not authorize merge/release. Fixtures are
synthetic and disposable.
