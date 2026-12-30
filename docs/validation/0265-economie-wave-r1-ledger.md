# Validation 0265 — Économie Wave R1 ledger essentials

<!-- evidence-metadata
date: 2026-12-30
environment: local
result: passed
products: economie
-->

Date: 2026-12-30
Status: passed — local automated and compiled-browser evidence only. This is
not real-phone, public hosting, production deployment or complete Wave R1
evidence.

## Scope

This validation covers Économie's Wave R1 ledger essentials: accounts,
buckets, quick expense/refund/income/transfer entry, exact amount helpers,
edit/delete behavior, transfer capture through the core contract and the exact
timestamp handling needed for same-day post-opening entries. It does not cover
effective-dated budget management screens, recurring/reconciliation screens,
stable history paging, backup/restore screens, Activity intelligence, Coach,
sensory capture or a public installable deployment.

## Evidence

`tool/gates_app.sh economie` passed. The gate includes the native and WASM
Économie bridge compositions plus Économie formatting, analysis and all 14
widget tests. Evidence log:
`/home/ubuntu/economie-ledger-gates-evidence.log`, SHA-256
`303da162962e201a60b1e434f2a97b9e13cfac3251f62a1412b238f5523552f6`.

`cargo test -q -p dutiva-core --features economie` passed 123/123 tests, and
`cargo clippy -p dutiva-core --features economie --all-targets -- -D warnings`
passed. The SQLCipher HMAC lines in the test log are expected negative-path
wrong-key/corruption drill output, not test failures. Evidence log:
`/home/ubuntu/economie-cargo-test-evidence.log`, SHA-256
`85684c176a67a9c5e1815f2021cb52699fdb13e75b3fd453d4afe6f29cc06e38`.

The release browser shell was built locally with `flutter build web --release
--wasm --no-web-resources-cdn --base-href /app/` immediately after the Économie
web core bridge build. The compiled shell contained non-empty
`pkg/dutiva_bridge.js` and `pkg/dutiva_bridge_bg.wasm` before the browser
drill ran.

A Chromium phone-sized browser drill over the real compiled WASM core opened
first-run setup, created an account with `CA$1,234.56`, added an exact
`CA$12.34` expense, verified the tracked-cash hero updated to `CA$1,222.22`,
verified the entry in Activity, edited it to `CA$15.00`, verified the corrected
entry, deleted it with confirmation, verified it disappeared and verified the
cash hero returned to `CA$1,234.56`. This drill exercises the same-day exact
timestamp path: a newly opened account is a reconciliation cutoff, so a quick
entry must carry the real current timestamp rather than a minute-truncated or
date-only value that can accidentally fall before the cutoff. Evidence log:
`/home/ubuntu/economie-browser-ledger-evidence.log`, SHA-256
`daad096bebfc178c5c36b04cb3ad74acc08a12100e9fb1a899a41e20e6a30b5a`.
Final browser screenshot: `/home/ubuntu/economie-ledger-browser.png`, SHA-256
`be6d152b433364df0bbf918c52991c8e97387fd6c75888a5d3adb614138f38aa`.

The supporting static checks passed: Économie's product feature-composition
shard, cross-product isolation contracts, wording validation, documentation
validation, `cargo fmt --check` and `cargo deny --workspace check advisories
bans sources`.

## Limits

The browser drill used a local HTTP server and fresh browser profile. It did
not test mobile Safari/Chrome installation, a real-phone PWA install, offline
restart, operating-system keyboard behavior, long-running browser storage or
multi-browser vault persistence. Account/bucket archive and restore behavior,
rounding confirmation, transfer capture and tax-metadata round-tripping are
covered by widget tests over the port plus Rust core tests; only create, edit,
delete, shell refresh and exact balance effects were drilled end-to-end in the
compiled browser.
