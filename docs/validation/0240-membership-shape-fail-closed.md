# Validation 0240: organization-membership shape fails closed

## Defect

HR/Careers, Press, Ops and Sentinel treat organization-membership reads as
replacement and routing evidence. Before the correction, a malformed non-array
membership response was silently interpreted as an empty membership list. The
door could therefore route a member as though they had no organization and
replace the cached membership set with empty state, even though the transport
had not supplied a conforming empty array.

## Reproducible failure

Exact focused pre-fix evidence:
`/home/ubuntu/membership-shape-prefix.log`, SHA-256
`872f007c30d5b30c27a1e901ba18ae4e9f093d2fd87d16de44616eaaf382ad6e`, rc101.
Four real public-core regressions failed, one each for HR/Careers, Press, Ops
and Sentinel: malformed object evidence did not fail closed. An initial partial
harness run inserted only the HR regression because a scripted edit stopped on a
fixture-pattern mismatch; it is preserved as
`/home/ubuntu/membership-shape-prefix-overbroad-partial.log`, SHA-256
`81139f37d1065ce39e67669587f56d6d4b61f957d02d400b9189500d52bf0427`, rc101, and
is not the final defect evidence.

## Root cause

The membership parsers used `as_array().map_or_else(Vec::new, ...)` or an
equivalent defaulting parse. That conflated two semantically different server
answers: a conforming empty array (the member truly has no organization) and a
malformed object/scalar response (no trustworthy membership evidence at all).

## Correction

Each organizational membership read now requires an array before parsing or
replacing local state. Malformed shape returns `CoreError::Server("bad_response")`.
A conforming empty array still means `NeedsOrganization`. Known rows with roles
the client does not understand retain their existing forward-compatibility
behavior; this validation changes only the outer collection shape. No public
facade signature changed.

## Regression and integration evidence

Focused corrected regression evidence:
`/home/ubuntu/membership-shape-focused.log`, SHA-256
`0b78bb3e51aae01f9dada09cc1f143c40f5fc43d0bdd3fe3cf7a1b42f0616408`, rc0:
all four organizational membership-shape regressions pass.

Mutation evidence: `/home/ubuntu/membership-shape-mutations.log`, SHA-256
`f59d248ba61b64984b75e261dcaff08739271249ca10100066df391e4f6df153`, rc0.
Four compile-valid product mutations independently removed the HR/Careers,
Press, Ops and Sentinel shape validations; every mutation was detected, the
corrected control passed, and all sources were restored byte-identically.

Static-contract evidence: `/home/ubuntu/membership-shape-static.log`, SHA-256
`fae0bce9718ace1925ec617a9e3fc8c6e9442907cb02808add64d314d8115e9d`, rc0,
83/83 tests. An initial static assertion was too sensitive to documentation
line wrapping; it is preserved as
`/home/ubuntu/membership-shape-static-invalid-wrapping.log`, SHA-256
`a2d22b31590f23152935c5c8bdf93022618051dfde009bb0606c412965bece97`, rc1, and
the corrected contract retains the same substance without depending on line
breaks. Documentation validation:
`/home/ubuntu/membership-shape-docs.log`, SHA-256
`8fee614373a49eb7fef66bb4e06ed3e6a4dca368871c1186f609643168fdeaa6`, rc0,
405 Markdown files clean.

Strict Rust evidence: `/home/ubuntu/membership-shape-rust-strict.log`,
SHA-256 `46584bf400a07889618ce6f9426b1ce31d3e23568a440bb6090682f09a017772`,
rc0, `fmt_rc:0`, `clippy_rc:0` and `test_rc:0`; the first library test binary
passed 1,286 tests with 15 ignored.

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

Conforming PostgreSQL/PostgREST cannot produce this malformed shape for these
ordinary collection/RPC membership endpoints. As with validation 0238, the
class is therefore validated as hostile or intermediary-corrupted response
evidence through the real public core against fake transport; no mock result
is being treated as proof of conforming production integration.

## Boundary

This validation covers only the outer shape of organization-membership reads
in HR/Careers, Press, Ops and Sentinel. It does not change invitation claims,
roles, module grants, organization-ceiling semantics, team reads, encryption,
cross-product isolation or hosted inference; does not deploy a migration; and
does not authorize merge/release. Fixtures are synthetic.
