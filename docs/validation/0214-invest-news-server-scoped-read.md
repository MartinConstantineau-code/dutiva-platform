# Validation 0214 — Invest news scope is read on the server

## Reproduced failure

Invest synced headlines by encoding every held and watched symbol in one
PostgREST `in.(...)` filter in the request URL. The unbounded member scope
therefore made the HTTP request line itself grow with the member's book and
watchlist.

The disposable PostgreSQL/PostgREST probe staged 6,001 synthetic watched
symbols. A short three-symbol headline query succeeded. The exact long query
shape was 78,168 bytes and the disposable transport reset the connection; the
real public Invest core then failed its synchronization as `Offline` before it
could replace the headline cache:

```text
news URL fixture: {"long_status": 0, "long_url_bytes": 78168,
"long_transport_error": "ConnectionResetError: [Errno 104] Connection reset by peer",
"short_rows": 3, "short_status": 200, "symbols": 6001}
news-url core rc:1
Error: Offline
RuntimeError: large Invest news scope broke the real public core sync
rc:1
```

Pre-fix log: `/home/ubuntu/invest-news-prefix.log`, SHA-256
`7ae02c101b948705f3698330a6acdf92aa717cb970536a5a1feaef50a4420c90`.

## Root cause

The client confused a filter encoding convenient for a few symbols with a
transport-safe synchronization contract. The scope belongs to the query input,
not the request-target; no proxy or HTTP server is obliged to accept an
arbitrarily long request line. A client-side chunk of the independent headline
read could not reconstruct the single global newest-first top-100 slice
without either over-reading unboundedly or risking one symbol crowding out
another inside a chunk.

## Correction

Migration `0071_invest_market_news_latest_rpc.sql` adds the stable,
security-invoker `invest_market_news_latest` RPC. The member's symbol scope is
posted as the RPC input, while row-level security on the underlying shared
table still applies. The server selects general rows plus the scoped symbols
in one newest-first bounded set, with the id breaking equal-time ties. The
core now posts `p_symbols` and `p_limit` to that RPC instead of placing the
scope in the URL. Muted sources keep their separate complete keyset read.

No public product facade API changed; binding regeneration was not required.

## Evidence

Focused standalone disposable PostgreSQL/PostgREST fixed log:
`/home/ubuntu/invest-news-live.log`, SHA-256
`faf21fc8dcc05b6f19242dd87304fbbafbcc908162e11e099655dbbb5b884bc4`, `rc:0`.
The same 78,168-byte direct URL shape still reset while a short query
succeeded, proving the fixture retained the transport constraint. The real
public core completed synchronization and reported exact boundary evidence:

```text
"headline_rows": 1
"target_present": true
"decoy_present": false
```

The target headline is rank 100 in the global newest-first slice; the decoy is
rank 101. Twenty newer out-of-scope headlines make a scope-ignoring read push
both outside the server's top 100. Validation initially used the general
Today view, where a watched-symbol target was legitimately absent from the
first five rows; that observability defect was corrected by reading the target
symbol's expanded list and holding the target synthetically before accepting
the passing evidence above.

Focused Rust regression: `/home/ubuntu/invest-news-rust-focused.log`, SHA-256
`87f14201b8ca0696b5b2bcbe8ee382afff1733edeba399cae14ea9acb3b89058`, 1/1,
`rc:0`. The regression proves a 6,001-symbol scope is posted to
`/rest/v1/rpc/invest_market_news_latest`, not encoded in an
`invest_market_news?` URL, with `p_limit: 100` and the target symbol present in
`p_symbols`.

Final cumulative static contracts: `/home/ubuntu/cumulative-static.log`,
SHA-256 `e96206e72815aebf2b1192ef6a878699f6cde86586c68e16c8604666845a2b62`,
61/61 passed, `rc:0`.

Final documentation validation: `/home/ubuntu/cumulative-docs.log`, SHA-256
`b54a74674b0ec7e3dea99d9e8b6bef66b370aba937463de78b0b318110fc1a22`, 382
Markdown files clean, `rc:0`.

Mutation evidence: `/home/ubuntu/invest-news-mutations.log`, SHA-256
`b251578efbb2c91fd923c1570002451eb1ef8681bb6b2ce1541ef9552ef48a79`, `rc:0`.
All four targeted mutations were detected: restoring the direct URL read,
posting an empty scope, dropping the server-side scope predicate and reversing
the newest-first order. The byte-identical restored controls passed, including
the live control `target_present: true`, `decoy_present: false` and the focused
unit control.

Repository-owned disposable PostgreSQL/PostgREST integration:
`/home/ubuntu/punctuation-row-live-fixed.log`, SHA-256
`bbd757a0e4158d6a3850da8fd7b46db7da7060f20583a7532f0cd8eea944d184`, `rc:0`.
Exact passing evidence repeats the 78,168-byte transport reset and the real
public-core result `headline_rows: 1`, `target_present: true`,
`decoy_present: false`. The same harness reran all pre-existing synchronization,
positions/trades/check-up pagination, market-price chunking, Tally transcript,
account/Charter/mute and internal-tier export proofs.

Final cumulative strict Rust evidence:
`/home/ubuntu/cumulative-0214-0217-rust-strict.log`, SHA-256
`dda25a88519ba7d29166db4e4cd278cc87f00c7b4f15ad5517fb66c4a883bb4c`, `rc:0`:
rustfmt check, strict all-products clippy and 1,204 passed/10 ignored tests.

Migration contracts: `/home/ubuntu/cumulative-migration-contract.log`, SHA-256
`2181ef815e966b73a527402709b198b2c67edf98e28a01ad9c015ecf5781ec92`, `rc:0`;
scanner `/home/ubuntu/cumulative-migration-scanner.log`, SHA-256
`08fe93b6c53dea92555aa333d4c6b1321f2ce70151caf7309f18210f7c058abd`, `rc:0`.

The first canonical full-gates attempt exposed an integration defect in this
validation's transfer: the real `Remote::rpc` trait feature gate still omitted
`news` after the server-side headlines implementation began using it, so the
executable feature-parity contract failed. The failed evidence is preserved at
`/home/ubuntu/cumulative-0214-0217-gates-first-failure.log`, SHA-256
`4aabf7d581fb8cc5eee26de56f29f0c5916913af993ed2f67f1b1849ee2e2d73`, `rc:1`.
The trait gate was corrected, and the exact parity suite passed at
`/home/ubuntu/rpc-feature-parity-fix.log`, SHA-256
`65c9bad9c64606e8b4c8fc728545b95dfb186dea2739a953ce63fb2f7003ca3f`, `rc:0`.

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

This validation covers the authoritative latest-headlines read used by Invest
sync. It does not make headlines an unbounded history product: the contract
remains the server's global newest-first slice of at most 100 rows. It does
not validate Tally's separate news digest, feed ingestion or production
Supabase proxy behaviour. This is synthetic disposable PostgreSQL/PostgREST
evidence, not hosted Supabase, production deployment or member-data evidence.
