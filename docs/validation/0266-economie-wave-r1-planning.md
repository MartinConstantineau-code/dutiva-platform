# Validation 0266 — Économie Wave R1 planning operations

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

This validation covers Économie's Wave R1 planning operations: effective-dated
bucket limits, exact budget-room transfers, recurring expense/refund/income
rules, automatic and manual occurrence handling, dependency-review visibility,
pause/archive/restore controls, friendly account checks and exact reconciliation
history. It does not cover stable history paging, backup/restore screens,
Activity intelligence, Coach, sensory capture or a public installable deployment.

## Evidence

`tool/gates_app.sh economie` passed. The gate includes the native and WASM
Économie bridge compositions plus Économie formatting, analysis and all 24
widget tests. Evidence log:
`/home/ubuntu/economie-planning-gates-evidence.log`, SHA-256
`54fb410180da93071abe3ee056ed1bf5f4d6ca93f31a708ac252e6a5059f148b`.

`cargo test -q -p dutiva-core --features economie` passed 124/124 tests, and
`cargo clippy -p dutiva-core --features economie --all-targets -- -D warnings`
passed. The SQLCipher HMAC lines in the test log are expected negative-path
wrong-key/corruption drill output, not test failures. Evidence log:
`/home/ubuntu/economie-planning-cargo-evidence.log`, SHA-256
`27e33a311745addd8068d21d12eca408f0a54a49481e0a15af8fa7010fa46209`.

The release browser shell was built locally with `flutter build web --release
--wasm --no-web-resources-cdn --base-href /app/` immediately after the Économie
web core bridge build. The compiled shell contained non-empty
`pkg/dutiva_bridge.js` and `pkg/dutiva_bridge_bg.wasm` before the browser
drill ran.

A Chromium phone-sized browser drill over the real compiled WASM core opened
first-run setup, created an account with `CA$1,234.56`, edited the Groceries &
Food monthly limit from `CA$450.00` to `CA$451.25`, moved exactly `CA$10.00` of
budget room from Essentials & Bills to Flexible Buffer, created an automatic
accountless recurring expense, verified its exact `CA$22.00` occurrence in
Recent entries and its next due date advancing to January 30, 2027, checked the
Everyday account against an observed `CA$1,000.00`, verified the exact
`−CA$234.56` correction result and verified both the opening and member check
rows in reconciliation history. Evidence log:
`/home/ubuntu/economie-planning-browser-evidence.log`, SHA-256
`d722fc7a9b6f08b04fe025cd7921398d62b1bee0f342b3d1a7ad7a0f41f9374a`.
Final browser screenshot: `/home/ubuntu/economie-planning-browser.png`, SHA-256
`4e5352a42b55897a46b7b9741863c88960ef3fc3179930534d967f0e54dece4d`.

The supporting static checks passed: Économie's product feature-composition
shard, cross-product isolation contracts, wording validation, documentation
validation, `cargo fmt --check` and `cargo deny --workspace check advisories
bans sources`. Combined evidence log:
`/home/ubuntu/economie-planning-static-evidence.log`, SHA-256
`6ed02be640cede902e51443d8ac5c3c372c7cefb585244afa86f5cd48b493600`.

## Limits

The browser drill used a local HTTP server and fresh browser profile. It did
not test mobile Safari/Chrome installation, a real-phone PWA install, offline
restart, operating-system keyboard behavior, long-running browser storage or
multi-browser vault persistence. Manual occurrence logging/skipping, dependency
review after schedule advancement, pause/resume/archive/restore behavior,
budget no-row/no-limit/explicit-zero distinctions and accountless-edit
preservation are covered by widget tests over the port plus Rust core tests;
only monthly-limit editing, budget transfer, automatic recurring commit,
friendly checking and reconciliation history were drilled end-to-end in the
compiled browser.
