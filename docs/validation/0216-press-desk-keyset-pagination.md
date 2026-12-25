# Validation 0216 — Press desk reads complete keyset pages

## Reproduced failure

Press read uncapped desk collections in id-ordered keyset pages, but treated
any short page as the end of the collection. `PostgREST` can enforce a lower
server row cap than the client's requested 1,000-row page, so the first
response can be short while later rows still exist.

The regression fixture modelled a 500-row server cap and 1,001 synthetic
mentions. Before the correction the public Press core synchronized only 500
mentions instead of 1,001:

```text
left: 500
right: 1001
```

Pre-fix focused log: `/home/ubuntu/press-prefix.log`, SHA-256
`ca298ac1dc00158b237ad837bfc6eefbcd413a531d848d30d39dd89bc3b3a1db`, `rc:101`.

## Root cause

Keyset cursors make row positions stable, but they do not make a short page a
completion signal when the server applies its own ceiling below the client's
requested page size. Completion is only an empty keyset page. The old loop
also treated a missing, malformed or repeated key as a reason to stop rather
than as malformed server evidence.

## Correction

Uncapped Press desk collections now continue id-ordered keyset reads until an
empty page. Every row must carry a valid UUID key; duplicated keys fail
`bad_pagination` and malformed keys fail `bad_response` rather than replacing
the desk cache with partial or ambiguous history. The regression requires the
terminal empty-page read after the 1,001st row.

No public product facade API changed; binding regeneration was not required.

## Evidence

Focused regression and related Press core evidence:
`/home/ubuntu/press-rust-focused.log`, SHA-256
`fb001d6da41305837e03324dca87e5ed88b486da460f34054850c61b42757396`, `rc:0`,
51 passed. This includes the capped 1,001-row desk regression and the
malformed/duplicated-key fail-closed regressions. The single regression also
passed immediately after the correction (`/home/ubuntu/press-focused.log`,
SHA-256 `b16b2902257ee9bd17066e7b94c6eea12c8213edd43cfc2c30a823947e8d7a10`).

Repository-owned disposable PostgreSQL/PostgREST integration:
`/home/ubuntu/press-live-final.log`, SHA-256
`05a80e1df375854217df55c0b6d5ca3354de985949b351ea1321ce9cdc9a6767`, `rc:0`.
The fixture applied every Press migration, capped PostgREST at 500 rows and
proved the direct first response exactly `{"direct_rows": 500,
"direct_status": 200, "direct_target_present": false}`. The real public Press
core then returned `{"mention_rows": 1001, "target_present": true}` through
the authenticated Supabase-shaped transport.

Mutation evidence: `/home/ubuntu/press-mutations.log`, SHA-256
`82cdbcf7a2112d2715eb534176ab18ef5a72617dea4b5b6138370cfd102910cb`, `rc:0`,
3/3 detected with byte-exact restoration. The detected mutations restored
short-page completion, accepted malformed keys and accepted duplicated keys.
An earlier mutation harness version was invalid evidence: its terminal-read
mutation did not compile after moving the page, and its duplicate mutation
removed the only type inference for the duplicate set. Both were corrected or
removed before acceptance rather than counted as product evidence.

Strict Rust evidence: `/home/ubuntu/press-rust-strict.log`, SHA-256
`6dc43b1ca2ee036d7c37f3d53488ceae3abdde07ddb1d6661f284274ade023a7`, `rc:0`:
rustfmt check, strict all-products clippy and 1,200 passed/10 ignored tests.
The first strict run exposed a test-only clippy naming conflict in the two new
fail-closed regressions; the binding was renamed and the corrected tree passed.

Final cumulative strict Rust evidence:
`/home/ubuntu/cumulative-0214-0217-rust-strict.log`, SHA-256
`dda25a88519ba7d29166db4e4cd278cc87f00c7b4f15ad5517fb66c4a883bb4c`, `rc:0`:
rustfmt check, strict all-products clippy and 1,204 passed/10 ignored tests.

Final cumulative static contracts: `/home/ubuntu/cumulative-static.log`,
SHA-256 `e96206e72815aebf2b1192ef6a878699f6cde86586c68e16c8604666845a2b62`,
61/61 passed, `rc:0`.

Final documentation validation: `/home/ubuntu/cumulative-docs.log`, SHA-256
`b54a74674b0ec7e3dea99d9e8b6bef66b370aba937463de78b0b318110fc1a22`, 382
Markdown files clean, `rc:0`.

The next canonical full-gates attempt exposed a feature-composition defect in
this validation's transfer: the new probe example was auto-discovered in the
JPEG XL composition, where Press is intentionally absent. The failed evidence
is preserved at `/home/ubuntu/cumulative-0214-0217-gates-second-failure.log`,
SHA-256 `99a35dc7c8706cc1384cb62e36885bb9bc97449ca04fdb3b515ec99d621b7db6`,
`rc:101`. The probe now declares its required Press feature and the harness
uses the Cargo target's hyphenated name; the exact JPEG XL clippy/test
composition passed at `/home/ubuntu/press-probe-feature-fix.log`, SHA-256
`af442a20f856aa963a1174d2a8bb8c7920f2eae5a4c8b2e2d9a2ee04463e632f`, `rc:0`.
The corrected harness invocation then reran the same live boundary successfully;
because its output is byte-identical, `/home/ubuntu/press-live-final.log` has
the same SHA-256 as the first passing live log.

Canonical full gates: `/home/ubuntu/cumulative-0214-0217-gates.log`,
SHA-256 `2e2a4353914d2eb1b941a5c7ddb9105e8119cd8ceb5fb2a6b5ac941b2ed930a6`,
`rc:0`, ending `linux native runtime: passed` and `all gates passed`.

Remaining evidence to record before closure: controlled pipeline and issue
evidence.

## Cumulative transfer note

Validations 0214, 0215, 0216 and 0217 were reproduced and corrected
independently, then transferred as one cumulative batch because their Invest
sync/export fixtures intersect. Their final strict Rust, canonical full gates
and controlled pipeline evidence applies to the combined tree; no regression,
integration or mutation assertion was skipped, removed or weakened.

## Boundary

This validation covers uncapped Press desk collections synchronized in id
order. The intentionally bounded pending-review queue and latest desk-run
reads remain bounded server-filtered views, not complete history claims. This
is synthetic disposable PostgreSQL/PostgREST evidence, not hosted Supabase,
production deployment or member-data evidence.
