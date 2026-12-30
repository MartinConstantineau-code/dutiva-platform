# Validation 0264 — Économie Wave R1 setup browser evidence

<!-- evidence-metadata
date: 2026-12-30
environment: local
result: passed
products: economie
-->

Date: 2026-12-30
Status: passed — local compiled-browser evidence only. This is not real-phone,
public hosting, production deployment or complete Wave R1 evidence.

## Scope

This validation covers Économie's first-run setup and browser vault behavior in
the compiled release web shell. It exists because Wave R1 setup is the first
member-facing flow that writes dated exact money records through the browser
WASM bridge. It does not cover transaction entry, management surfaces,
backup/restore screens, Activity intelligence, Coach, sensory capture or a
public installable deployment.

## Evidence

The release browser shell was built locally with `flutter build web --release
--wasm --no-web-resources-cdn --base-href /app/` after the Économie web core
bridge build. The compiled shell contained non-empty `pkg/dutiva_bridge.js` and
`pkg/dutiva_bridge_bg.wasm` before the browser drills ran.

A Chromium phone-sized browser drill opened the first-run setup, typed the
account name, exact opening balance `1234.56`, optional monthly income
`2400.00` and payday day `15`, finished setup and reached Today with the exact
hero `CA$1,234.56`. The drill also proves the browser timezone/calendar path
and setup write composition completed far enough to render the committed
account. Evidence log: `/home/ubuntu/economie-browser-setup-evidence.log`,
SHA-256 `3deff48d4e5ef3de0d20a25694ff7eaff8c4b9cc5edd5ceb55784a87eb29ee77`.

The product-scoped browser recovery shard passed in Chromium, Firefox and
WebKit:

- unreadable-vault confirmed recovery coverage: 3/3 browser/product pairs;
- missing cross-origin isolation unsupported-setup coverage: 3/3 pairs;
- save-failure retry-warning coverage: 3/3 pairs.

The two skipped cases are the harness's Wellness-only historical partial-vault
drill and Library-only partial-erasure drill, both outside this product shard.
Evidence log: `/home/ubuntu/economie-browser-recovery-final.log`, SHA-256
`a303b59790fa4de1c14488504db939ff1ab8a96e6ea26c98d771522c26e4c85f`.

## Limits

The browser drills used a local HTTP server and fresh browser profiles. The
service-worker registration fallback still logs the expected local-server scope
error before falling back; deployment must provide the correct service-worker
scope/header behavior. No mobile Safari/Chrome installation prompt, real-phone
PWA install, offline restart, OS keyboard, or long-running browser storage
behavior was evidenced here.
