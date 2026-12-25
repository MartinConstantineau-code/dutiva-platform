# Validation 0228 — private-note request keyset paging

## Defect

The private-note inbox read every request where the member was sender or
recipient in one response explicitly limited to 50 rows. Actionable incoming
consent requests past that truncation were silently absent, even though they
remained server-held and awaiting the member's decision.

## Root cause

The read combined both membership directions in one `or` query, imposed an
arbitrary client-side row cap, treated one response as complete, and had no
keyset continuation or validation of malformed, duplicated or non-monotonic
server pagination evidence.

## Correction

The core now reads the sender side and recipient side as two explicit complete
newest-first `(created_at, id)` keyset scans, bounded at 500 rows per request,
then merges them locally in the same order. A server constraint prevents a row
from being both sides for one member, so the two scans cannot overlap for a
valid server row. Each row must carry a valid RFC 3339 instant and canonical
lowercase UUID cursor key; duplicated or non-monotonic evidence fails closed
as `bad_pagination`, and malformed key evidence fails closed as `bad_response`.
This is complete multi-request keyset paging, not snapshot isolation. No public
facade signature changed.

## Evidence

Exact pre-fix regression:
`/home/ubuntu/requests-prefix.log`, SHA-256
`d46f548e4ea83a26040e4b9b994ca6401d3e61703b24e950c15ebecd529821cb`, rc101:
with 151 server-held pending requests, a 100-row fake-transport cap and the
pre-existing explicit 50-row client limit, the public inbox returned 50 rows
instead of 151.

Focused corrected regression evidence:
`/home/ubuntu/requests-focused.log`, SHA-256
`f7924307e2d46af225aeb5adb820b65c99edec5ec1080b2e4d49a39834b81b4e`, rc0: the capped list,
malformed-evidence fail-closed regression and duplicated-evidence fail-closed
regression pass.

Disposable PostgreSQL/PostgREST integration:
`/home/ubuntu/requests-live.log`, SHA-256
`266f5096046955567e17f9a4a7973753cfd9de0cdfb18c7e295ea0975c6afaba`, rc0. The fixture replayed the
Wellness migration history and capped PostgREST at 40 rows. The direct
recipient-side first page contained exactly 40 rows without the oldest target.
The real public Wellness facade returned all 41 incoming requests, including
the target with exact body `target request`. Two invalid fixture attempts are
preserved as `/home/ubuntu/requests-live-pair-fixture-invalid.log` and
`/home/ubuntu/requests-live-id-collision-invalid.log`; they exposed fixture
constraint/collision mistakes before any product evidence was accepted.

Mutation evidence: `/home/ubuntu/requests-mutations.log`, SHA-256
`dce7bee6990e12426586dacbd777f52b98d8e56c5cef06c8f75ed06ce3a0a0e5`, rc0: 3/3 compile-valid product
mutations were detected, the corrected control passed, and the edited Rust
source file was restored byte-exactly. The mutations separately stopped after
the first page, disabled the keyset cursor filter, and dropped every collected
row.

Transferred focused regression evidence:
`/home/ubuntu/cumulative-focused-main-final.log`, SHA-256
`f54760973667c49aa79816ed15c00aca9fff7ccb891db13ccab9da9a85b4060f`, rc0.
The grouped final run passes 3 blocked-member, 3 note-request, 10
Press/Ops/HR invitation and 3 Sentinel invitation regressions.

Cumulative strict Rust evidence:
`/home/ubuntu/sentinel-rust-strict-scratch.log`, SHA-256
`fd1d7e2480aa272453e16c832a15bb03b2508d01123c940a95d086b6f312046e`, rc0:
format, clippy with warnings denied and workspace tests passed, including
1,254 first-library tests passed and 12 ignored.

Transferred static-contract evidence:
`/home/ubuntu/cumulative-static-main-final.log`, SHA-256
`86d778923437f60edb360299f08d597ecff680a002ff776d0ce85f38d128f3e5`, rc0,
73/73 tests.

Documentation validation:
`/home/ubuntu/cumulative-docs-main-final.log`, SHA-256
`6dc1eb548182c6709531218001acf4fee73f9cbfdfa285a692082d7ec66316c0`, rc0,
395 Markdown files clean.

Canonical full gates: `/home/ubuntu/cumulative-gates-main.log`, SHA-256
`b33fcc5171d8cd3a939e9541d6baec88f0b1a44cc8fb99a25d1aee9ec22a5dd6`, rc0. The one canonical run covered the batched validations
0227-0231, including the required browser matrices and native Linux runtime
drill.

Controlled pipeline:
[`3242906442`](https://gitlab.com/martin.constantineau/dutiva-platform/-/pipelines/3242906442)
passed 39/39 executable jobs; manual `voice-tuning` and `voice-local` were
not run. Five Deno jobs initially failed before product execution because
Docker Hub rate-limited image pulls, and those exact jobs passed when retried
after the pinned image was locally available. Issue evidence is posted at
[issue #3 note 4566874822](https://gitlab.com/martin.constantineau/dutiva-platform/-/issues/3#note_4566874822).

The first correction attempt reproduced the earlier line-continuation defect:
spaces inside the assembled request URL made equality values include trailing
spaces in the fake transport. Focused evidence exposed it before integration;
the final implementation uses one continuous URL. A first live fixture also
violated the server's one-open-request-per-pair constraint by giving one
sender many pending requests to the same recipient. That invalid fixture run
is preserved separately; final integration uses unique synthetic sender pairs.

## Boundary

This validation covers only complete reads of the request rows already selected
for the member's inbox. It does not change request consent semantics,
moderation, server-side retention, or which statuses the inbox displays; does
not claim snapshot isolation; does not deploy a migration; and does not
authorize merge/release. Fixtures are synthetic and disposable.
