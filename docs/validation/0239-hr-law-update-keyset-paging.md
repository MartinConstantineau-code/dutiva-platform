# Validation 0239: HR law-update keyset paging

## Defect

HR sync read the watched-law change feed through one newest-first request
explicitly bounded at 50 rows. The facade and wiki describe the watched laws'
changes without a 50-row product cap, while sync replacement-caches the feed
for the active organization. After 50 customer-facing changes, older server
rows were absent from the read and could be removed from the clean local cache
even though they remained part of the watched-law history.

## Reproducible failure

Exact unit regression evidence:
`/home/ubuntu/hr-law-prefix.log`, SHA-256
`080dae95d54bd5e7d8326072eca499ea717ab3a59b8eb4325681d8ba72168d33`, rc101.
The real HR core sync stored 50 of 51 server-held watched-law changes
(`left: 50`, `right: 51`). An initial fixture-authoring attempt had a Rust
format-string syntax error before any product evidence was accepted; it is
preserved as `/home/ubuntu/hr-law-prefix-invalid-format.log`, SHA-256
`25242b656ea7df38fa1baa54f681c168ffeb75e619d8da17c87dbdaabf1290b3`, rc101,
and is not defect evidence.

Disposable PostgreSQL/PostgREST reproduced the same boundary through the real
migration history, JWT/RLS path and public facade:
`/home/ubuntu/hr-law-live-prefix.log`, SHA-256
`8b0de6b47460be885a7afa4c01f2be1ab15f272698c68f544ef9d17b0961b1c8`, rc1.
The direct explicitly bounded read returned 50 rows without the oldest change,
and the public HR core probe returned `law_rows:50` and
`law_target_present:false`. The same run proved the already corrected employee,
posting, application and invitation reads still returned every row. An initial
fixture ordering made the target one of the newest rows and was invalid for the
intended boundary; it is preserved as
`/home/ubuntu/hr-law-live-prefix-invalid-fixture.log`, SHA-256
`62992c5c6d51a152c58b03833185a6813c092823aed96c9fa9f126c671c6559d`, rc1, and
is not defect evidence.

## Root cause

The law feed was copied from the web's newest-first bounded panel read even
though the native sync uses it as replacement-cache state. It was explicitly
excluded from the ascending-id keyset rule used by the other HR replacement
collections, so there was no continuation, no terminal empty-page proof and no
UUID cursor validation.

## Correction

The filtered watched-law change feed is now read in ascending id keyset pages
bounded at the shared sync page size until an explicit empty page proves
completion. UUID keys are required; malformed evidence fails closed as
`bad_response`, and duplicated evidence fails closed as `bad_pagination`.
Local presentation remains newest first. This is complete multi-request keyset
paging, not snapshot isolation. No public facade signature changed.

## Regression and integration evidence

Focused corrected regression evidence:
`/home/ubuntu/hr-law-focused.log`, SHA-256
`05a3ec62909901acb447ef51ac1d903412c38024718ac9787208ac552c36eb4b`, rc0:
the 51-row regression passes with the terminal empty-page read required, and
malformed/duplicated evidence regressions fail closed.

Corrected disposable PostgreSQL/PostgREST integration:
`/home/ubuntu/hr-law-live.log`, SHA-256
`d843a852c88fb07d6db924fa83d2891a2adef80e73bd29a2270d4c7bea8e51cc`, rc0.
The real public HR core returned all 501 watched-law changes with the oldest
target present, while employees, invitations, postings and applications also
remained complete.

Mutation evidence: `/home/ubuntu/hr-law-mutations.log`, SHA-256
`4991afad1ee44eb23ed6fd88e3246d1c63c22185fdde4f1065a4eb57ecdc8979`, rc0.
Four compile-valid product mutations were detected: law updates unpaged, the
keyset filter removed, UUID validation disabled and duplicate validation
disabled; the corrected control passed and the source hash was restored. An
initial duplicate-validation mutation was compile-invalid because removing the
only `HashSet` insertion left its type unknowable; it is preserved as
`/home/ubuntu/hr-law-mutations-invalid-compile.log`, SHA-256
`f8e07f03e2013a11d70ee66ff3dafd8fee47334b2833824bc7a2dd8466cf42c1`, rc1, and
is not counted as mutation evidence.

Static-contract evidence: `/home/ubuntu/hr-law-static.log`, SHA-256
`4a3b3771b68b55cf9068d61955a3a4dde3397b41a56d8851400829fc6ee755f1`, rc0,
82/82 tests. Documentation validation: `/home/ubuntu/hr-law-docs.log`,
SHA-256 `9a69d7835870ed511c6c2329db7c1438aab729c03a0dc0e897f2018bf300a450`,
rc0, 404 Markdown files clean.

Strict Rust evidence: `/home/ubuntu/hr-law-rust-strict.log`, SHA-256
`f8d9a324d2a7aaa59efb97f6f3f06afbfa23ce2c4e819652e18755259c2df196`, rc0,
`fmt_rc:0`, `clippy_rc:0` and `test_rc:0`; the first library test binary passed
1,282 tests with 15 ignored.

Transferred focused regression evidence shared by validations 0239–0242:
`/home/ubuntu/0239-0242-focused-main.log`, SHA-256
`1e72c4baf4ba649310b52d8f7a03be884a48e9e552a5eb1bf1e795aef08c15f4`, rc0: 3/3 law-update regressions, 4/4 membership-shape
regressions, the Ops team-shape regression and 5/5 row-shape regressions pass
in the main tree.

Transferred static-contract evidence:
`/home/ubuntu/0239-0242-static-main.log`, SHA-256
`330a29b6043389c156aecf77949cc24c700dd0c4fb18d4516a5f11247621c67c`, rc0, 85/85 tests.

Transferred documentation validation:
`/home/ubuntu/0239-0242-docs-main.log`, SHA-256
`ba31cdb0042809f0490fea6aca9052bbdd676308eb16ffd7b6646a82b795b25f`, rc0, 407 Markdown files clean.

Cumulative strict Rust evidence covering validations 0239–0242:
`/home/ubuntu/membership-row-rust-strict.log`, SHA-256
`db0823e61cb7ce9b5cc1e44302ae87e8ffadc44aae7a97d8ea8b2d64c04289cd`, rc0, `fmt_rc:0`, `clippy_rc:0` and `test_rc:0`; the first library
test binary passed 1,290 tests with 15 ignored.

Canonical full gates: `/home/ubuntu/0239-0242-gates-main.log`, SHA-256
`49c302ec40c00e72516357a05ad65a1e1d18189e17115b0d48ab1a2ac7e94d15`, rc0,
ending `== all gates passed` with browser recovery coverage 24, historical
partial coverage 9, unsupported-setup coverage 24, partial-erasure coverage 3
and save-retry coverage 24.

Controlled pipeline: [3244169744](https://gitlab.com/martin.constantineau/dutiva-platform/-/pipelines/3244169744) succeeded on commit `88ce8f248ec15b31f759519827c15a2cecbe12e9` with 39 successful executable jobs; the two manual voice jobs were not run. The ephemeral Docker runner was then paused/inactive. Issue evidence: [issue #3 note 4569349087](https://gitlab.com/martin.constantineau/dutiva-platform/-/issues/3#note_4569349087).

## Boundary

This validation covers only HR's filtered watched-law change feed. It does not
change law-monitoring ingestion, digest review, jurisdiction coverage,
authorization, encryption, cross-product isolation or hosted inference; does
not deploy a migration; and does not authorize merge/release. Fixtures are
synthetic and disposable.
