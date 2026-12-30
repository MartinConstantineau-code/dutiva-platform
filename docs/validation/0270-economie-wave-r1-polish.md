# Validation 0270 — Économie Wave R1 polish and accessibility pass

<!-- evidence-metadata
date: 2026-12-30
environment: local
result: passed
products: economie
-->

Date: 2026-12-30
Status: passed — local automated and compiled-browser evidence only. This is
not real-phone, public hosting, production deployment, AI-quality or complete
Économie restoration evidence.

## Scope

This validation covers the Wave R1 polish pass: product-aware high contrast,
hide-counts behavior for passive money amounts and entry counts, focus-mode
suppression of optional pace/detail/AI interpretation while exact ledger facts
remain visible, reduced-motion sheet/dialog/date/time behavior, browser quick
find with a shortcut Chrome does not reserve, low-stimulation theme behavior,
English/French copy, light/dark and accent-palette controls, phone and wide
layouts, and keyboard/mouse/pointer operation. It does not cover sensory
capture, Coach chat, rewards, notifications, synchronization, legacy import,
bank/provider integration or production deployment.

## Evidence

`tool/gates_app.sh economie` passed. The gate includes the native and WASM
Économie bridge compositions plus Économie formatting, analysis and all 41
widget tests. Coverage includes hide-counts with exact rounding confirmation,
focus mode keeping exact facts while hiding pace/detail/AI interpretation,
reduced-motion sheet position, low-stimulation splash/highlight removal, wide
rail layout and the existing ledger/history/data/AI fallback regressions.
Evidence log: `/home/ubuntu/economie-polish-gates-evidence-final.log`, SHA-256
`fcf9e7db3ee8621a98a590a022d6a57ad2455374927da88c4b826ecb658f0ea0`.

The shared package gates passed for `packages/dutiva_access`,
`packages/dutiva_l10n` and `packages/dutiva_design`. Coverage includes the
Économie product-token high-contrast regression, the shared reduced-motion
helpers, adaptive navigation, quick-find behavior and the final 105/105
design-package tests. Evidence log:
`/home/ubuntu/economie-polish-package-gates-final.log`, SHA-256
`53488d01e500cd3135025c049172ef06415691cae64047bec95fa57153192b0e`.

The release browser shell was built locally with `flutter build web --release
--wasm --no-web-resources-cdn --base-href /app/` after the Économie web core
bridge build. Build evidence log:
`/home/ubuntu/economie-polish-web-build.log`, SHA-256
`b9d98a687b12303a678944003755f014cabb525f1fe999f2901499a8f2da7c81`.

A Chromium browser drill over the real compiled WASM core completed setup with
`CA$1,234.56`, added a `CA$12.34` expense and verified the exact tracked-cash
result. It exercised keyboard destination navigation with Alt+2/Alt+1, opened
quick find with Alt+K in the browser, opened settings by pointer, enabled hide
counts, focus mode, reduced motion and high contrast, verified passive amounts
became bullets while exact monthly facts remained available, verified pace and
detailed facts were tucked away in focus mode, then selected Dark, Sunset Clay
and Français. The phone screenshot shows the French dark Sunset Clay settings
surface; the wide screenshot shows the compact navigation rail at 1100 px.
Evidence log: `/home/ubuntu/economie-polish-browser.log`, SHA-256
`6e16b3075a686de93c653153bc8ec142bb5c6bab1e78a597ad0b0d6553a1695a`. Phone
screenshot: `/home/ubuntu/economie-polish-phone-fr-dark.png`, SHA-256
`f4a832a41dda04d467681cbd0bbcffebd7ef2340607ce3cec894504a4366de9f`. Wide
screenshot: `/home/ubuntu/economie-polish-wide.png`, SHA-256
`ad781d194346889e42878666b5e192163009023d9e7663a91be8dac51f6a6db0`.

The supporting static checks passed: Économie's product feature-composition
shard, documentation validation, wording validation, assistant-surface
validation, validation-index freshness and `cargo deny --workspace check
advisories bans sources`. Static evidence log:
`/home/ubuntu/economie-polish-static-evidence-final.log`, SHA-256
`9f3727fa734ec1741eb43484e830f3375b74f4fa2e2f28bb3ab3905abd3590b7`.

## Limits

Widget tests use a fake core port for screen behavior. The browser drill uses
the real compiled WASM core in a fresh local browser profile, but it is not a
real phone install, offline restart, long-running storage test, multi-browser
matrix, screen-reader test or public hosting test. Flutter web does not
reliably expose compact navigation-rail labels as individual browser semantics
nodes; the browser drill therefore proves the wide rail through the exact
81-pixel content boundary and screenshot evidence, while widget tests prove
rail structure and destination behavior directly.

No Android, iOS, Windows, macOS or Linux native rendering was tested in this
slice. No physical keyboard, screen reader, touch screen, device reduced-motion
setting or system high-contrast setting was tested. The browser drill toggled
the app's own access controls; it did not prove every low-stimulation visual
surface because rewards and the full Coach experience are not implemented yet.
AI insight quality remains governed by Validation 0269 and the model-backed
surface remains hidden by default.
