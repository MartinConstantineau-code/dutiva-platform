# Validation 0217 — Keyset logic-tree cursors encode punctuation as data

## Reproduced failure

The cumulative disposable PostgreSQL/PostgREST export fixture staged a muted
source containing plus, slash and comma punctuation. After the first capped
page, the replacement-cache read built a composite `(created_at, source)`
cursor inside a PostgREST `or`/`and` logic tree. The comma was single-encoded;
after one URL decode it was parsed as logic syntax rather than as part of the
source value. PostgREST answered `400`, and the real public core's pre-export
sync became `incomplete: server: http_400` even though the export rows
themselves were present.

Exact failing upstream evidence:

```text
GET /invest_news_source_mutes?select=source,created_at&order=created_at.asc,source.asc&or=(created_at.gt...,and(created_at.eq...,source.gt.export-source-0499%2B%2F%2C)) -> 400
"failed to parse logic tree"
```

Pre-fix integrated log: `/home/ubuntu/export-punctuation-prefix.log`, SHA-256
`837823cf307712293123da658ac059a89541d58d0ded75f659f81aee27068c0f`, `rc:0`
only because the harness had a second observability defect: it verified row
completeness but did not require `sync: complete`.

## Root cause

PostgREST parses an `or`/`and` logic tree after one URL decode. A
single-encoded comma, parenthesis or other structural character therefore
becomes logic syntax before value decoding (`PGRST100`). A first boundary probe
appeared to accept double encoding, but exact equality and typed-value probes proved
that hypothesis wrong: double-encoded text compared as literal percent text
and a double-encoded timestamp failed type casting. Quoted values with
ordinary single encoding inside the quotes were the only uniformly correct
form: exact text equality and exact timestamp equality both succeeded.

Exact mechanism probe: `/home/ubuntu/postgrest-logic-encoding-exact.log`,
SHA-256 `8af98c837680c45658950095d41bf3390d86967e44c99b03700cb9e7d211bf7d`,
`rc:0`. The invalidated double-encoding integration attempt is preserved at
`/home/ubuntu/punctuation-export-live.log`, SHA-256
`7b35d8564c58c0c6795221839d21110928126b75d14a6050acce521f8c48c08c` (`rc:1`,
timestamp type error), and `/home/ubuntu/punctuation-row-live.log`, SHA-256
`340017738d6169b74df4ee195c23869331e93df308d0123414b9362358cfc0e6` (`rc:1`).

## Correction

The correction uses uniform quoted single encoding inside logic trees.
`core/dutiva-core/src/supabase.rs` now has `logic_query_value` for values
embedded in PostgREST logic trees and uses it for composite creation/tie
keyset cursors. `core/dutiva-core/src/account.rs` independently applies the
same quoted single encoding to composite export cursor values inside its
`or`/`and` alternatives. Values in single-column filters outside a logic
tree keep normal unquoted single encoding.

The text-key regression now requires punctuation in the tie key and exact
quoted single-encoded cursor evidence. The export cursor regression requires
exact quoted single encoding across a composite key boundary. The disposable
integration fixtures seed punctuation in both a muted-source cursor and a composite
market-snapshot cursor, and the export harness now requires `sync: complete`
rather than accepting a partial copy whose sync failed.

No public product facade API changed; binding regeneration was not required.

## Evidence

Focused regressions: `/home/ubuntu/punctuation-focused.log`, SHA-256
`35a81e9afff9ed6948cc59dd91974ba55e3adfbd4251c64e639a6463e0dcd8cd`, `rc:0`:
37 export-focused tests, the punctuation-bearing text-key keyset regression,
and the exact encoding regression all passed. The first quoted-encoding run
exposed a stale test expectation that simple composite values remain unquoted;
the expectation was corrected to the uniform quoted form rather than weakening
the assertion.

Fixed live replacement-cache integration:
`/home/ubuntu/punctuation-row-live-fixed.log`, SHA-256
`bbd757a0e4158d6a3850da8fd7b46db7da7060f20583a7532f0cd8eea944d184`, `rc:0`.
The complete row-sync harness passed with the muted-source target carrying
`+,/` punctuation while preserving all pre-existing row-sync, pagination and
server-scoped news proofs.

Fixed live export integration:
`/home/ubuntu/punctuation-export-live-fixed.log`, SHA-256
`74cc734ddd965c1ed25f46d16eea28c9c587e24e40d76c175c80fb7c927a6853`, `rc:0`.
The direct first pages were exactly 500 rows with every ordered target absent;
punctuation-bearing mute and market-snapshot fixture rows were explicitly
present in those pages. The real public-core copy then contained all 501 rows
of each shape, every ordered target and `sync: complete`.

Mutation evidence: `/home/ubuntu/punctuation-mutations.log`, SHA-256
`deab3dc98c631643dac6e2721ac83150dee61383cc7e1bd2744dcdf461e2f88f`, `rc:0`,
2/2 detected with byte-exact restoration. The detected mutations removed
logic-tree quoting from the replacement-cache cursor helper and from the
composite export cursor helper; both restored controls passed.

The first strict Rust run exposed a documentation lint defect in the new
helper comment (`PostgREST` lacked backticks under `clippy::doc_markdown`). The
comment was corrected, and the exact strict clippy composition passed at
`/home/ubuntu/punctuation-clippy-fix.log`, SHA-256
`bc0bb733d22fd58ccd64935d47358a1bda64aa252d46dcab107ffdc2b9accee3`, `rc:0`.
The failed clippy log was overwritten by the required rerun, so no hash is
claimed for it. The next strict run exposed stale unquoted cursor expectations
in four pre-existing keyset tests
(`/home/ubuntu/cumulative-0214-0217-rust-strict-first-failure.log`, SHA-256
`557301fa3520d3061a3ae326465ffc7c2ed1d512f87e7df0f95ad9f28b53fb99`, `rc:101`).
The expectations were corrected to the implemented quoted form; the exact four
regressions then passed at `/home/ubuntu/keyset-cursor-test-fix.log`, SHA-256
`923af6762da1d91029f5a02459780ccfc1437b2c7f4ab39b15abcdb7a10e06d1`, `rc:0`.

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

This validation covers cursor values embedded in PostgREST `or`/`and` logic
trees for replacement-cache and member-export keyset reads. It does not make
multi-request reads snapshot-isolated, does not deploy a migration, and does
not authorize merge or release. Fixtures are synthetic and disposable.
