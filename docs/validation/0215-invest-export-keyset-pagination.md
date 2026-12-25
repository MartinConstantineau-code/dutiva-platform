# Validation 0215 — member-copy export keyset pagination

## Defect

The member-copy export requested `limit=1000` pages by numeric `offset` and
treated any response shorter than 1,000 rows as completion. PostgREST can cap
a response below the requested page size (`max-rows`). In that case the first
capped response was already “short”, so the export stopped after one partial
page and silently omitted server-owned rows. Numeric offsets also remain
unsafe under concurrent writes.

## Reproducible failure

Disposable PostgreSQL/PostgREST evidence capped the transport at 500 rows and
staged 501 synthetic rows in three export shapes: an id-keyed watchlist, a
text-keyed muted-news-source table and a composite-keyed market snapshot
table. Every direct first response contained exactly 500 rows. The real
public-core export then returned only 500 rows for each table and omitted all
three ordered targets while reporting `sync: complete`.

Pre-fix evidence: `/home/ubuntu/invest-export-prefix.log`, SHA-256
`f631e6a8f368a41229178d62dc1da38570abeb654220aa461aa5453df2b45d67`, exit 1.
Exact copied rows included `invest_watchlist: 500`,
`watchlist_target_present: false`, `invest_news_source_mutes: 500`,
`mute_target_present: false`, `invest_market_snapshots: 500` and
`snapshot_target_present: false`.

## Root cause

The export conflated the requested client page size with the server's actual
response size. A lower server cap made a partial first response look like a
final page. The correct completion signal for a deterministic collection scan
is an empty keyset page after the last row, not a response smaller than the
client's requested limit.

## Correction

`core/dutiva-core/src/account.rs` now reads every multi-row export table
through deterministic keyset pages. `id` is the key where the table has one;
owner-scoped tables use the same deterministic keys already used for export
ordering, including composite market-snapshot keys. Cursor values are encoded
into PostgREST comparison filters; composite cursors use strict lexicographic
progression and quoted single encoding inside PostgREST logic trees. Only
an empty page completes a table. Missing, non-scalar or duplicated cursor evidence fails the copy as `bad_response` rather than
silently truncating it. Tables that are owner-unique by construction keep a
single unkeyed owner-scoped read.

`core/dutiva-core/src/api.rs` now makes the export regression server cap each
response at 500 rows. The fake transport answers keyset reads rather than
offset reads, so the pre-correction implementation fails the existing export
test instead of passing through an implementation-specific mock.

`backends/invest/supabase/tests/export_paging_postgrest.py` is the
repository-owned disposable integration harness. It stages 501 rows capped at 500 rows
per server response for an id-keyed table, a text-keyed table and a
composite-keyed market snapshot table, then requires the real public-core
member copy to contain every row and every ordered target.

## Evidence

- Focused regression: `/home/ubuntu/invest-export-rust-focused.log`, SHA-256 `52235e05cae8c1dda3cc5357e8d659286ff7c91451d0abf6818e76f89ba94896`, 37 export-focused tests passed, including the final cursor read that must return an empty page before completion.
- Fixed live integration: `/home/ubuntu/punctuation-export-live-fixed.log`, SHA-256 `74cc734ddd965c1ed25f46d16eea28c9c587e24e40d76c175c80fb7c927a6853`, exit 0. Every direct first page contained exactly 500 rows with its ordered target absent; punctuation-bearing mute and composite-snapshot fixture rows were explicitly present. The real public-core copy contained exactly 501 rows in each fixture table, all three ordered targets and `sync: complete`; the composite-key target crossed the first asset-class key boundary.
- Mutation evidence: `/home/ubuntu/invest-export-mutations.log`, SHA-256 `3edfba904f4cc105aa2a2e385d174bfb734ba6b5ae869e4ce77073050cbe1c52`, 3/3 detected with byte-exact restoration. The detected mutations reintroduced short-page completion, dropped the first composite lexicographic alternative and weakened strict cursor progression. An earlier composite mutation fixture put the boundary row in the wrong asset-class order, and the first short-page mutation checked before appending the page rather than reproducing the original truncation shape; both were invalid harness evidence, corrected and rerun before acceptance.
- Final cumulative static contracts: `/home/ubuntu/cumulative-static.log`,
SHA-256 `e96206e72815aebf2b1192ef6a878699f6cde86586c68e16c8604666845a2b62`,
61/61 passed, `rc:0`.
- Final documentation validation: `/home/ubuntu/cumulative-docs.log`, SHA-256
`b54a74674b0ec7e3dea99d9e8b6bef66b370aba937463de78b0b318110fc1a22`, 382
Markdown files clean, `rc:0`.
- Strict Rust evidence: `/home/ubuntu/invest-export-rust-strict.log`, SHA-256 `23399756701279286c5e8ee775835bc6bf4b01fc4d2a3e49a4dbc73c8ef95d56`, `rc:0`: strict all-products clippy and 1,200 passed/10 ignored tests.
- Final cumulative strict Rust evidence: `/home/ubuntu/cumulative-0214-0217-rust-strict.log`, SHA-256 `dda25a88519ba7d29166db4e4cd278cc87f00c7b4f15ad5517fb66c4a883bb4c`, `rc:0`: rustfmt check, strict all-products clippy and 1,204 passed/10 ignored tests.
- Canonical full gates: `/home/ubuntu/cumulative-0214-0217-gates.log`,
  SHA-256 `2e2a4353914d2eb1b941a5c7ddb9105e8119cd8ceb5fb2a6b5ac941b2ed930a6`,
  `rc:0`, ending `linux native runtime: passed` and `all gates passed`.
- Controlled pipeline: pending.

## Cumulative transfer note

Validations 0214, 0215, 0216 and 0217 were reproduced and corrected
independently, then transferred as one cumulative batch because their Invest
sync/export fixtures intersect. Their final strict Rust, canonical full gates
and controlled pipeline evidence applies to the combined tree; no regression,
integration or mutation assertion was skipped, removed or weakened.

## Boundary

This validation covers completeness of the member-copy export reads when the
server caps responses below the client's requested page size. It does not make
the multi-request export one snapshot-isolated transaction, does not decide
export tax-year semantics, does not deploy a migration, and does not authorize
merge or release.
