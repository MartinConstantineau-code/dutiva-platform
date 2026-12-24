# Validation 0241: Ops team shape fails closed

## Defect

Ops uses the `ops_team` RPC as replacement evidence for the organization's
cached member list during the door read. Before the correction, a malformed
non-array team response was flattened as though it were an empty array. That
corrupted transport evidence could replace the cached member list with empty
state even though the server had not supplied a conforming empty array.

## Reproducible failure

Exact focused pre-fix evidence:
`/home/ubuntu/ops-team-shape-prefix.log`, SHA-256
`215666e8af287c37d21697659e6f214e8035b0c051110707b22e3768f7d30585`, rc101.
The real public Ops core regression failed: malformed object evidence did not
fail closed.

## Root cause

The team reader used `as_array().into_iter().flatten()`, the standard silent
empty fallback for a mismatched JSON shape. In this reader the answer is not
an optional direct-view list; it is replacement evidence for cached team
state. The two cases must not be conflated.

## Correction

The `ops_team` reader now requires an array before row normalization or cache
replacement. Malformed shape returns `CoreError::Server("bad_response")`; a
conforming empty array still replaces the cache as empty. No public facade
signature changed.

## Regression and integration evidence

Focused corrected regression evidence:
`/home/ubuntu/ops-team-shape-focused.log`, SHA-256
`375732b464bec547dea0ef6a1b656913d68cf589ca31933a86fc8016b3325da3`, rc0.

Mutation evidence: `/home/ubuntu/ops-team-shape-mutations.log`, SHA-256
`190b761df23c2234c5a1d71d34050642c10427fd4490a3ee56f000ca7ff48ebe`, rc0.
The compile-valid product mutation removing team-shape validation was
detected, the corrected control passed, and the source was restored
byte-identically.

Static-contract evidence: `/home/ubuntu/ops-team-shape-static.log`, SHA-256
`bcecb90e5628d9c4e22450bf087a836b1d75a5f89863825f4a0ea825492f1fc7`, rc0,
84/84 tests. An initial static assertion was too sensitive to validation-doc
line wrapping; it is preserved as
`/home/ubuntu/ops-team-shape-static-invalid-wrapping.log`, SHA-256
`addc588c9638ba11be67ba52b716e6914ea722d9bad4c7bcdd3d8fd86e7ae8d8`, rc1, and
the corrected contract retains the same substance without depending on line
breaks. Documentation validation:
`/home/ubuntu/ops-team-shape-docs.log`, SHA-256
`d12beda2d7590807c99ec389dbcd7357dfb79ba895b0b393bc77b91b70d97ec7`, rc0,
406 Markdown files clean.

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

Conforming PostgreSQL/PostgREST cannot produce this malformed shape for the
ordinary team RPC. The class is therefore validated as hostile or
intermediary-corrupted response evidence through the real public core against
fake transport; this is not represented as conforming production integration
proof.

## Boundary

This validation covers only the outer shape of the Ops team replacement read.
It does not change team authorization, membership routing, roles, module
grants, organization-ceiling semantics, encryption, cross-product isolation or
hosted inference; does not deploy a migration; and does not authorize
merge/release. Fixtures are synthetic.
