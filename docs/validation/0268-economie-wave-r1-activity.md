# Validation 0268 — Économie Wave R1 deterministic Activity intelligence

<!-- evidence-metadata
date: 2026-12-30
environment: local
result: passed
products: economie
-->

Date: 2026-12-30
Status: passed — local automated and compiled-browser evidence only. This is
not real-phone, public hosting, production deployment, AI-insight or complete
Wave R1 evidence.

## Scope

This validation covers deterministic Activity intelligence and filtered
history: exact factual summaries by bucket, mood and month; deterministic
current-month pace with exact comparison evidence; title/note substring search;
entry type, account, bucket, mood, tax-review and civil-date filters in the
core contract; the thin Flutter Activity surface; and browser-visible exact
facts. It does not cover AI-generated interpretation, affordability advice,
Coach, sensory capture, multi-device sync, legacy import or a public
installable deployment.

## Evidence

`tool/gates_app.sh economie` passed. The gate includes the native and WASM
Économie bridge compositions plus Économie formatting, analysis and all 33
tests in the Économie widget evidence file. Evidence log:
`/home/ubuntu/economie-activity-gates-evidence.log`, SHA-256
`3b14f6bd69d0c7331c80cd1ed1fed95753b4d72f28ff5e130a73d65b9a7ed503`.

`cargo test -q -p dutiva-core --features economie` passed 128/128 tests,
including exact search/filter, grouping, pace-window, rounding and validation
coverage. `cargo check -q -p dutiva_bridge --no-default-features --features
economie` passed, and `cargo clippy -p dutiva-core --target
wasm32-unknown-unknown --no-default-features --features economie -- -D
warnings` passed. The SQLCipher HMAC lines in the test log are expected
negative-path wrong-key/corruption drill output, not test failures. Evidence
log: `/home/ubuntu/economie-activity-rust-evidence.log`, SHA-256
`4ad0bb03953b2b5afe9e4775853e05e57e98d97355a9bcd70fd89fb3afd0c4a8`.

The release browser shell was built locally with `flutter build web --release
--wasm --no-web-resources-cdn --base-href /app/` after the Économie web core
bridge build. Build evidence log:
`/home/ubuntu/economie-activity-web-build.log`, SHA-256
`6f7a10fdcebca5288ed224af4585aa6395e8a443a135e32c4e2c412f5e6865ff`.

A Chromium phone-sized browser drill over the real compiled WASM core completed
setup with `CA$1,234.56`, added `CA$12.34` Browser groceries and `CA$5.00`
Coffee expenses, opened Activity and verified exact current-month facts
(`Net spending: CA$17.34`, `Income: CA$0.00`, `Entries: 2`), deterministic
pace wording, the uncertainty sentence and exact evidence dates. It opened
Detailed facts and verified bucket, mood and monthly grouped sections. It then
verified title/note search narrowing and clearing, applied an end-date filter
that hid both current-day rows, cleared the filter and verified both rows
returned. Evidence log: `/home/ubuntu/economie-activity-browser.log`, SHA-256
`be999bec914f5e1148b276e1b6caa4f8a207e3636e82c8b294bdf668b44d024b`. Final
browser screenshot: `/home/ubuntu/economie-activity-browser.png`, SHA-256
`00a2b5c185e114f870fc78e6ef628c32a3e0fa8d5037500140b727f53b8bcb60`.

The supporting static checks passed: Économie's product feature-composition
shard, cross-product isolation contracts, wording validation, documentation
validation and `cargo deny --workspace check advisories bans sources`.
Combined evidence log: `/home/ubuntu/economie-activity-static-evidence.log`,
SHA-256 `c050fd68df8362c081322dbc5669c19ad1aaaf83145ad81d3a661505b804d0a7`.

## Limits

The browser drill used a local HTTP server and a fresh browser profile. It is
real compiled-browser evidence over the real WASM core, but it is not a real
phone install, operating-system browser share/download test, offline restart,
long-running storage test, multi-browser matrix or production hosting test.
Browser semantic extraction does not expose every static empty-state string
reliably; widget evidence covers the exact filter-count and no-match copy,
while the browser drill proves the visible row-level filtering outcome.

Widget tests use a fake core port for screen behavior. Exact aggregation,
filtering and pace rules are separately covered by Rust core tests, and the
compiled-browser drill covers their integration through the real bridge. This
slice does not test Android, iOS, Windows, macOS or Linux native rendering. It
does not activate or evaluate AI-generated insights; deterministic facts remain
the only interpretation surface here.
