# Validation 0211: Invest market-price chunking

## Defect and reproducible failure

Before the correction, each Invest synchronization read every market-price row
for the held symbols in one filtered `PostgREST` response and then replaced the
device's portfolio cache from that answer. The filter had no ordering or
completion cursor. One response can be capped independently of the client's
requested limit, so a capped response silently dropped held price marks. The
same unbounded `in.(...)` filter also made the request URL grow with the size
of the member's book.

The pre-fix disposable PostgreSQL/PostgREST probe staged 1,001 synthetic
positions and one matching feed price for every symbol. The direct filtered
first response held exactly 1,000 rows and omitted the target. The real public
Invest core then reported:

```text
"snapshot_priced_rows": 1000
"target_price_source": "avg_cost"
"target_unpriced": true
"unpriced_rows": 1
RuntimeError: capped Invest market-price reads omitted server-held rows
rc:1
```

Pre-fix log: `/home/ubuntu/invest-prices-prefix.log`, SHA-256
`e72b5030a00330f443a760fba4b61b07c60246dc040b75b69fd90e0b7dbcbfc3`.

## Root cause

The read confused one successful filtered response with the complete held set.
It was neither paginated nor bounded below the server's response cap.

## Correction

The core reads held price marks in bounded chunks of 32 distinct symbols and
concatenates every chunk before replacing the portfolio cache. A symbol can
have manual and feed marks across asset classes, so 32 keeps the largest
current response comfortably below a 1,000-row server cap; the small chunks
also keep request URLs bounded. Malformed rows still fail closed through the
existing typed response decoding. Empty books issue no price request.

No public product facade API changed; binding regeneration was not required.

## Evidence

Focused standalone disposable PostgreSQL/PostgREST fixed log:
`/home/ubuntu/invest-prices-live.log`, SHA-256
`16b8489c58be4133817aac1fdf70c8806816a1480e6426ac2afdac8b56dea0c0`, `rc:0`.
Exact passing evidence:

```text
"direct_rows": 1000, "direct_target_present": false
"snapshot_priced_rows": 1001
"target_price_source": "snapshot"
"target_unpriced": false
"unpriced_rows": 0
```

Focused Rust regression: `/home/ubuntu/invest-prices-rust-focused.log`,
SHA-256 `590d6972813d7523ff4cb7bce36d89c8d925e142adcfa07b8b758705884285b7`,
1/1, `rc:0`.

Mutation evidence: `/home/ubuntu/invest-prices-mutations.log`, SHA-256
`c62d5ff42ae6b115902e35272041c11dca9a7c708ebc4221c74cf166bbf9e24c`, `rc:0`.
All three targeted wiring mutations were detected: a single filtered response,
one oversized 1,001-symbol chunk and first-chunk-only concatenation. The
byte-identical restored control passed. One earlier mutation attempt used a
1,000-symbol chunk, which still gave the target its own second chunk and was
therefore an invalid mutation fixture rather than product evidence; it is
preserved as `/home/ubuntu/invest-prices-mutations-invalid-fixture.log`,
SHA-256 `42da8dbea499c233f8f07dc38a88b474bf3631ce3822b86943f143291d38f7ec`.

Static contracts: `/tmp/prices-static.log`, SHA-256
`3ee3a6a522607ccf7ea6e56f25481e19c1236beb2df433957c58f2301fe1bce3`, 55/55,
`rc:0`.

Documentation validation: `/tmp/prices-docs.log`, SHA-256
`1c58dd204dbecd7edd3aeb3598f12c686104897e5164f32383e19491abbe490e`, 376
Markdown files clean, `rc:0`.

Strict Rust evidence: `/home/ubuntu/invest-prices-rust-strict.log`, SHA-256
`1207dab8deb41ea4d9a06c52a638bb79ea986c3fcebaa2600d1a31ef92243e0f`, `rc:0`:
rustfmt check, strict all-products clippy and 1,197 passed/10 ignored tests.
Validation also exposed two strict-integration harness defects in the probe
(`range_plus_one` and a too-long `main` after successive pagination modes);
both were corrected before this final evidence.

Repository-owned disposable PostgreSQL/PostgREST integration:
`/home/ubuntu/invest-prices-integrated-live.log`, SHA-256
`0986af8529d1184d71fb9175760aa9ca4592bf093a03029c8bedf71c9c940fb0`, `rc:0`.
Exact passing evidence repeats the direct 1,000-row cap without the target and
the real public-core result `snapshot_priced_rows: 1001`,
`target_price_source: "snapshot"`, `target_unpriced: false` and
`unpriced_rows: 0`. The same harness reran all pre-existing synchronization,
positions/trades/check-up pagination and internal-tier export proofs.

Canonical full gates: `/home/ubuntu/gates-0211.log`, SHA-256
`0db3dcfad7a31bbf72e038c2824bc081fcf64ff22536b31492a38d7c82620b6f`,
`== all gates passed`, `rc:0`. The run included rustfmt, strict clippy, all
core tests, feature composition, dependency-security, WASM, JPEG XL, speech,
Flutter analysis/tests, browser matrices, documentation, migration contracts,
static contracts, generated-code parity and the native Linux runtime drill.

Remaining evidence to record before closure: controlled pipeline and issue
evidence.

## Boundary

This validation covers `invest_market_snapshots` rows for symbols held by the
member. It does not claim complete paging for finite shared FX rows, bounded
book/index history, bounded overnight insights, intentionally bounded Tally or
news history, or unvalidated Charter/account/mute collections. This is
synthetic disposable PostgreSQL/PostgREST evidence, not hosted Supabase,
production deployment or member-data evidence.
