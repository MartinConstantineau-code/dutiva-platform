# Validation 0237: Press pending-suggestion keyset paging

## Defect

Press sync read the server-written pending review queue through one request
explicitly bounded at `limit=200`. The queue is replacement-cached on the
device: after 200 pending suggestions, older pending server rows were absent
from the read and could be removed from the clean local cache even though they
still waited for review. The public facade has no separate review-queue
pagination contract, so this was silent truncation rather than a product cap.

## Reproducible failure

Exact unit regression evidence:
`/home/ubuntu/press-suggestions-prefix.log`, SHA-256
`1ea678f714e3987eb8fde8c15d45e3880dbd6409dff30cd0b0738cb1e71db80c`, rc101.
The real Press core sync stored 200 of 201 server-held pending suggestions
(`left: 200`, `right: 201`).

Disposable PostgreSQL/PostgREST reproduced the same defect through the real
migration history, JWT/RLS path and public facade:
`/home/ubuntu/press-suggestions-live-prefix.log`, SHA-256
`7d9bf02adec5755ad6ea3aa0bff9bd64cbb27f336c66118e74d76c98ff3c9010`, rc1.
The direct limited fixture returned 200 rows without the oldest pending
suggestion, and the public core probe returned `suggestion_rows:200` and
`suggestion_target_present:false`. The same run proved the already corrected
mention and invitation reads still returned all 1,001/501 rows.

## Root cause

The review queue was treated as a deliberately bounded read even though the
product contract is the pending queue as last synced, not merely the newest
200 rows. It had no keyset continuation, no terminal empty-page proof and no
validation of malformed, duplicated or non-ascending pagination evidence.
Because sync replaces clean local rows, truncation could delete local evidence
of still-pending server work.

## Correction

The pending review queue now scans backward composite `created_at`/`id`
keyset pages, bounded at 200 rows per request, until an empty page proves
completion. Every row must carry valid lowercase UUID and RFC 3339 key
evidence; malformed evidence fails closed as `bad_response`, while duplicated
or non-ascending evidence fails closed as `bad_pagination`. This is complete
multi-request keyset paging, not snapshot isolation. The sweep's explicitly
latest-few desk runs remain deliberately bounded and unchanged. No public
facade signature changed.

The shared backward-key helper now accepts Press's `press_workspace` feature
for the validation and encoding operations it uses. Helpers used only by
community/Mira remain behind their narrower feature gate.

## Regression and integration evidence

Focused corrected regression evidence:
`/home/ubuntu/press-suggestions-focused.log`, SHA-256
`15cab0f22b9959089a492b3d9f56bc5ef57768e8d40b7286ef01568939e28669`, rc0:
the 201-suggestion regression passes with the terminal empty-page read
required, and the malformed/duplicated evidence regressions fail closed.

Corrected disposable PostgreSQL/PostgREST integration:
`/home/ubuntu/press-suggestions-live.log`, SHA-256
`2e2b34c198c212a2179be939ca9a59e3575f400207a68d83a9cc8a771051453d`, rc0.
The real public Press facade returned all 201 pending suggestions with the
oldest present through the same fixture whose direct limited read returned
only 200 rows. The same harness also proved no regression to the complete
1,001-row mention and 501-row invitation reads.

Mutation evidence after the final fixture-fidelity correction:
`/home/ubuntu/press-suggestions-mutations.log`, SHA-256
`74be93c857b2e6f686e049eaa1167cb3fa897381c6d48d9e81243fac475b6562`, rc0:
4/4 compile-valid product mutations were detected, the corrected control
passed, and the edited Rust source was restored byte-exactly. The mutations
separately removed the cursor filter, treated the first page as complete,
disabled key validation and disabled duplicate/non-ascending validation. The
pre-fixture correction mutation run is superseded, not evidence for the final
source.

Static-contract evidence:
`/home/ubuntu/press-suggestions-static.log`, SHA-256
`7026c5c3647b801dd1710400c85722cb25b6b695677bb6263c43069b3b65688b`, rc0,
80/80 tests. An initial static-contract authoring attempt had a Python string
syntax error before any product evidence was accepted; it is preserved as
`/home/ubuntu/press-suggestions-static-invalid-syntax.log`, SHA-256
`a84530fcba52c6f693ca768e8ea690d002c32f93cc341e19aaec9aeea7154b5d`, rc1, and
is not product evidence.

Documentation validation:
`/home/ubuntu/press-suggestions-docs.log`, SHA-256
`399bf62f77c87a4867967ee7e1e9b2bdbbaab10971a65c61c63af12f6316fb7c`, rc0,
402 Markdown files clean.

Strict validation initially exposed a fixture-fidelity defect, not a product
weakening: two pre-existing Press fixtures inserted server suggestions without
the database-required `created_at` key evidence, so the corrected fail-closed
reader properly returned `bad_response`. The failed strict run is preserved as
`/home/ubuntu/press-suggestions-rust-strict-invalid-fixture.log`, SHA-256
`3601604a21d8ef4f365d3683fdcef5da14ea04147102102966ae1749bbf4718a`, with two
fixture-dependent failures. The fixtures were corrected to model the database
default explicitly, and the two exact regressions pass in
`/home/ubuntu/press-suggestions-fixture-focused.log`, SHA-256
`e48b1fcc9a38a48b7e4e398af699bfc72c73d287c2d9a6110b6a43eb1b335852`, rc0.

Strict Rust evidence after the fixture correction:
`/home/ubuntu/press-suggestions-rust-strict.log`, SHA-256
`60f788afb432f7d732ae43d9ecbcac258bd345c90d0566dc3d66933ff0a0a6a5`, rc0,
`fmt_rc:0`, `clippy_rc:0` and `test_rc:0`; the first library test binary passed
1,274 tests with 15 ignored.

Transferred focused regression evidence:
`/home/ubuntu/0237-limited-focused-main.log`, SHA-256
`4e7089cf7d5e99ff7ab4e4d21faf832313e10058bf38825b033d0de64fcf4d70`, rc0,
proves the 201-row pending-review regression in the main tree;
`/home/ubuntu/0237-0238-focused-main.log`, SHA-256
`97fc58f3e5177dd1f5162535ee8181842c31b795ab113a0ced53eba9c840f9e1`, rc0,
proves the malformed/duplicated evidence regressions there.

Transferred static-contract evidence shared with validation 0238:
`/home/ubuntu/0237-0238-static-main.log`, SHA-256
`34cf3b37ff40625b3ff11f29b01c9410c70836ef1f3371dabb08f70a01c86e5a`, rc0,
81/81 tests.

Transferred documentation validation shared with validation 0238:
`/home/ubuntu/0237-0238-docs-main.log`, SHA-256
`001b5e792f1f7fa91aacf5e8dc3759bb6d0a5e181208afe5ef6b75dde639dd49`, rc0,
403 Markdown files clean.

Canonical full-gates evidence shared by validations 0237 and 0238:
`/home/ubuntu/0237-0238-gates-main.log`, SHA-256
`e2362c7810f6aa06ce9710b7f32acfbad526fa9c8629586c725f48c3c1cc385b`, rc0, ending `== all gates passed`.

Controlled pipeline evidence: pipeline `3243861154` succeeded with 39/39
successful executable jobs; manual `voice-tuning` and `voice-local` were not
run. The controlled ephemeral runner was paused/inactive afterward. Issue
evidence is issue #3 note `4568650060`.

## Boundary

This validation covers only Press's server-written pending review queue. It
does not change suggestion authorization/resolution, agent ceilings, desk-run
retention, mutable desk-row conflict handling, encryption, cross-product
isolation or hosted inference; does not deploy a migration; and does not
authorize merge/release. Fixtures are synthetic and disposable.
