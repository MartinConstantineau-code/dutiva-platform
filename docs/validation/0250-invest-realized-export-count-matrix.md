# Validation 0250 — Invest realized-export fill-count matrix

Date: 2026-12-28
Status: implemented; focused, live, mutation and canonical full-gates evidence passed

## Scope and validation gap

Issue #4's acceptance requires the realized-gains export validated at fill
counts 0, 1, 500, 1000 and 2001+. The SQL fixtures already proved the export
RPC complete beyond one server page and exact at the 100,000-fill refusal
boundary (`realized_export_test.sql`, `realized_export_cap_boundary.sql`,
`realized_export_cap_refusal.sql`); validations 0089–0093 proved the snapshot
concurrency, malformed-row fail-closed behavior and auth expiry. What was
missing was the count matrix itself at the client boundary: exact row
completeness and exact decimal text through the render path, the transport
parse path, and the real PostgREST transport at each count.

No product implementation defect was exposed; the gap closed here was missing
evidence, and the new coverage is regression-tested against mutations.

## Implemented regression coverage

1. `trades::tests::the_csv_carries_every_fill_across_the_count_matrix` renders
   the CSV at counts 0/1/500/1000/2001 and asserts the header plus exactly one
   row per in-year sale, filled_at ordering, and exact decimal text on the
   first and last rows; buys and out-of-year sales never count at any size.
2. `supabase::tests::realized_export_parse_carries_every_fill_across_the_count_matrix`
   parses single-JSON snapshot responses at the same counts and asserts exact
   decimal text (`1.50000000` + per-row micro-units) on the first and last
   rows, so neither scale nor float coercion can truncate or round the export.
3. `backends/invest/supabase/tests/realized_export_matrix_postgrest.py` seeds
   five synthetic members holding exactly 0/1/500/1000/2001 in-year sell fills
   (plus buy and out-of-year noise rows) in disposable loopback-only
   PostgreSQL 18/PostgREST v14.1 after every migration, and calls the real RPC
   transport for each member. Passed:
   `0=0 1=1 500=500 1000=1000 2001=2001`, exact decimal boundary text and
   currencies intact; member scoping holds since each count matches exactly.
   The fixture is wired into `tool/backend_checks_local.sh invest-postgrest`,
   so the canonical gates execute it on every run.

## Mutation evidence

Three compile-valid mutations, each applied to the real source, verified
detected, then reverted byte-exact:

1. truncating the rendered sales at 1000 rows — the count-matrix render test
   failed at count 1000 (`the header plus every in-year sale`);
2. reversing the sale ordering — the render test failed at count 500 first row;
3. truncating the parsed transport rows at 1000 — the parse-matrix test failed
   at count 2001.

Restored sources re-passed all realized-export tests.

## Boundaries

Synthetic disposable fixtures only; no production data, migration, deployment
or merge. The 100,001+ server refusal boundary remains covered by the existing
SQL fixtures; the client-side `realized_export_too_large` guard and its
bilingual error surface are unchanged. The export year zone remains the device
zone as implemented and disclosed; the founder's zone-policy decision for
issue #4 is unaffected by this evidence.

## Canonical gates

`/home/ubuntu/export-matrix-gates.log` SHA-256
`4e69bdc9079ae598907d6c69cb748f1d6fe04aa6761ace3c63dc037180541ed4` — rc0,
`== all gates passed`, including the gate-wired disposable PostgreSQL/PostgREST
fill-count matrix fixture inside `invest-postgrest` mode.

Controlled-pipeline and issue evidence: pipeline
[3245030938](https://gitlab.com/martin.constantineau/dutiva-platform/-/pipelines/3245030938)
passed 39/39 executable jobs on commit
`93a05b9f` (manual voice jobs not run);
the ephemeral runner was paused/inactive afterwards. Issue #4 closing evidence note:
`4570824062`; the issue is closed with the founder zone-policy question recorded
as an open product-policy decision outside the written acceptance.
