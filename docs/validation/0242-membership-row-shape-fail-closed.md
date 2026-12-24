# Validation 0242: organization-membership row shape fails closed

## Defect

Validation 0240 closed the outer non-array membership-shape hole and validation
0241 closed the same outer-shape hole in Ops's team replacement read. Review of
those corrections exposed the remaining row-shape hole: an array-shaped
membership or team response could contain rows missing required
organization/member/role/module fields. Those rows were silently skipped,
defaulted, or allowed to collapse the whole membership parse into an empty
list. Corrupted evidence could therefore still be reinterpreted as lost
membership, authorization or team state.

## Reproducible failure

Exact focused pre-fix evidence:

- `/home/ubuntu/membership-row-prefix.log`, SHA-256
  `fadfc197ea7437f4c72c993718a517e1e806fb95930b805ccd3af34e0314408c`, rc101:
  the HR/Careers, Press and Sentinel membership-row regressions failed before
  correction. The two Ops assertions in that combined log are retained only as
  an invalid-fixture record because the first Ops harness inserted the fixture
  field without returning malformed rows.
- `/home/ubuntu/ops-row-prefix-valid.log`, SHA-256
  `e12a22d73fda6ef6f4752c5a78565feee673dc4d167381e7d39f6f9ced988550`, rc101:
  after correcting only the disposable Ops fixture, both exact Ops membership
  and team row regressions failed before the product correction.

Together these are 5/5 valid real public-core reproductions.

## Root cause

The parsers used `unwrap_or_default`, `filter_map` or lossy scalar/array
defaults after validating only the outer array shape. That conflated missing
required row evidence with legitimate absence or forward-compatible optional
fields.

## Correction

Each organizational membership parser now requires its contractually required
row fields and fails malformed row evidence as
`CoreError::Server("bad_response")` before replacing local state. Ops team
rows receive the same treatment before member-id normalization and cache
replacement. Contracted module arrays must contain only strings.
Expiry/closing flags are required booleans rather than defaulting open,
contracted nullable timestamps must be present as null or strings, contact
metadata must be present in the Press contract shape, and organization
ceilings must be objects. Sentinel's scan ceiling must be present and within
the client's integer representation. Rows with an unknown but otherwise
well-formed HR role retain the existing unknown-role forward compatibility
behavior: they are skipped intentionally rather than treated as malformed
transport evidence. No public facade signature changed.

## Regression and integration evidence

Focused corrected regression evidence:
`/home/ubuntu/membership-row-focused.log`, SHA-256
`2e2f498eecca0c25926cbee7376198758f6e91b178270f51e2e2f45276f76495`, rc0,
5/5 regressions pass.

Mutation evidence: `/home/ubuntu/membership-row-mutations.log`, SHA-256
`3494db52baa486b52ffefeca3b3b5f0f8a970024621b002f7a192ca6672c077d`, rc0.
5/5 compile-valid product mutations were detected; the corrected control
passed and files were restored byte-exact from captured original bytes. An earlier mutation run used the wrong pre-correction prefix
source after transfer and is retained only as an invalid-harness record
(`/home/ubuntu/membership-row-mutations-invalid-pattern.log`, SHA-256
`19b81d1210ee3a84aaa5b482c727bfdebdfc9d4459f93c6e8442621c34a72a56`).

Static contracts: `/home/ubuntu/membership-row-static.log`, SHA-256
`02af5b5107d8ff59b4811e5d53de6c0ecdd2dd7239bdfb2d5e04cb7f2c897b72`, rc0,
85/85 tests. An earlier exact line-wrap-sensitive assertion failed statically
(`/home/ubuntu/membership-row-static-invalid.log`, SHA-256
`f5fb961cd7211accd5c25deae2cc3ff1855c7c7e7f94fbcf8ce559927f7d0054`); the
assertion was corrected to stable semantic strings without weakening product
assertions.

Documentation validation: `/home/ubuntu/membership-row-docs.log`, SHA-256
`ba31cdb0042809f0490fea6aca9052bbdd676308eb16ffd7b6646a82b795b25f`, rc0,
407 Markdown files clean.

An earlier strict run was invalidated before acceptance by a Clippy
single-element-loop defect in the first strengthening patch
(`/home/ubuntu/membership-row-rust-strict-invalid-single-loop.log`, SHA-256
`5aa92590396283469166a3144cff9563c981116640492928c1d636f55c68e31a`); the style
defect was corrected without weakening row validation.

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

Conforming PostgreSQL/PostgREST cannot produce these malformed rows when the
reviewed RPC/table contracts are deployed correctly. The class is validated as
hostile, intermediary-corrupted or version-drift response evidence through the
real public core against fake transport; this is not represented as conforming
production integration proof.

## Boundary

This validation covers only row shape in organizational membership evidence
and Ops's replacement team evidence. It does not change role semantics,
unknown-role forward compatibility, invitations, organization ceilings, team
authorization, encryption, cross-product isolation or hosted inference; does
not deploy a migration; and does not authorize merge/release. Fixtures are
synthetic.
