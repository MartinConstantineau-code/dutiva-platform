# Validation 0150: Library browser runtime, isolation failure classification and text accessibility

Date: 2026-12-20

## Scope

This validation covers the browser Library runtime evidence slice and two real
defects it exposed:

1. a browser/deployment missing cross-origin isolation was classified as an
   unreadable vault, which could offer destructive start-fresh recovery even
   though nothing had been found corrupt;
2. Library's plaintext viewer rendered text visually, but the Flutter web
   release-WASM semantics did not expose that text to browser automation or
   Chromium's accessibility tree.

It also moves the pinned Python Playwright browser-regression toolchain from
1.65.3 to 1.66.1. That move is required for truthful Firefox file-chooser
evidence: 1.65.x Firefox automation can emit a spurious file-chooser `cancel`
before `change`, which is a harness artifact rather than product behavior.

This is local automated browser evidence only. It is not production deployment
evidence, physical-device evidence, physical screen-reader evidence, installed
web-app evidence, large-media evidence, or proof that every product screen is
accessible. The new Library matrix is executable but is not yet wired into CI
or `tool/gates.sh`.

## Reproduction and root cause: unsupported isolation misclassified as corruption

`apps/library/test/browser_app_matrix.py` serves the production-shaped release
WASM build twice. The isolated server sends the reviewed deployment shape:

```text
Cross-Origin-Opener-Policy: same-origin
Cross-Origin-Embedder-Policy: require-corp
Cross-Origin-Resource-Policy: same-origin
```

The plain server deliberately omits those headers. On the pre-fix tree the
plain-server regression failed in Chromium, Firefox and WebKit because the new
non-destructive unsupported-setup copy never appeared
(`/home/ubuntu/library-browser-missing-isolation-prefix.log`, 1 test, 3 browser
errors, 140.071 s). Manual reproduction showed the underlying failure: the web
core's worker pool panicked with `SharedArrayBuffer transfer requires
self.crossOriginIsolated`, startup fell into the generic browser-vault-open
failure path, and the destructive start-fresh recovery path was available even
though the vault bytes had not been found corrupt.

The root cause was a missing failure boundary in `openProductWebVault`: an
environment/deployment incapability was allowed to reach the same error
classification as an encrypted copy that truly could not open. The correction
checks `crossOriginIsolated` before opening or claiming the vault. Missing
isolation now throws `WebVaultUnsupportedFailure`; it is never a
`WebVaultOpenFailure`. Every web product maps that failure to the shared
bilingual `FrameText.browserCopyUnsupported` copy, and no product's recovery
branch treats it as permission to erase the browser copy. A genuine unreadable
vault still uses `WebVaultOpenFailure` and its confirmed recovery flow.

The English copy was kept deliberately factual: the browser cannot run the app
in this setup, nothing was erased, and the person can reload or use a current
browser. The French copy is self-authored and part of the regenerated review
catalogue.

## Reproduction and root cause: visible plaintext absent from browser semantics

After the first browser matrix passed its storage/key-flow checks, the matrix
was strengthened to open an imported plaintext file. On the pre-fix tree all
three browsers timed out at:

```text
page.get_by_text(PLAINTEXT).wait_for(timeout=15000)
```

with `waiting for get_by_text("library plaintext probe marker") to be visible`
(`/home/ubuntu/library-browser-accessibility-prefix.log`, 3 tests, 3 browser
errors, 83.161 s). The visual screenshot showed the plaintext rendered on
canvas. A semantics DOM dump showed the surrounding controls but an empty
semantic node at the plaintext rectangle, with no role, label or text.

The root cause was the viewer's use of a read-only `SelectableText`. In this
Flutter web release-WASM runtime that editable-text shape reaches browser
semantics as an empty editable node. The correction is at the UI accessibility
layer: plain text now uses static `Text` inside `SelectionArea`, Flutter's
selection surface. The widget regression now also requires the `text-view`
widget to be inside a `SelectionArea`, so the browser-specific shape is not
casually reverted when the heavier browser matrix is not run. Chromium browser
evidence below proves keyboard select-all/copy of the exact plaintext.
Pointer-drag copy and physical pointer/assistive-technology evidence remain
outstanding.

## Browser matrix evidence

The production-shaped build completed locally:

```text
flutter build web --release --wasm --no-web-resources-cdn --base-href /app/
✓ Built build/web
```

The final matrix ran with Python Playwright 1.66.1 and its bundled browser
binaries: Chromium 161.0.8219.4, Firefox 162.0.1 and WebKit 27.2. The final
result was:

```text
python3 apps/library/test/browser_app_matrix.py
Ran 3 tests in 49.436s
OK
exit:0
```

(`/home/ubuntu/library-browser-matrix-final-0150.log`)

The three tests prove, with persistent browser profiles and synthetic plaintext
only:

- missing isolation is actually absent (`window.crossOriginIsolated` is not
  true) on the plain server;
- in Chromium, Firefox and WebKit that misconfiguration shows the
  unsupported-setup copy, says nothing was erased, and has no `Start fresh on
  this browser` button;
- the isolated production-shaped server boots the release-WASM app in all
  three engines;
- browser runtime resource entries are first-party only;
- the first-use key notice button has keyboard focus semantics and Enter
  activates it;
- the recovery-code dialog exposes localized Copy and Close controls;
- a text fixture imports through the real browser file chooser;
- the first assistant question can be answered with the fully manual mode;
- OPFS contains `library.vault` and sealed `library/*.chunk` data, and no OPFS
  file contains the plaintext marker before opening, after opening, or after
  the close-and-reopen persistence check;
- opening the text item exposes the plaintext as browser semantic text in
  Chromium, Firefox and WebKit;
- in Chromium the same plaintext is present in the real CDP
  `Accessibility.getFullAXTree` result, not merely in pixels or test-side
  widget state;
- in Chromium keyboard select-all/copy copies the exact plaintext plus its
  source newline;
- after waiting for the browser vault keeper's snapshot interval, closing the
  browser context and reopening the same persistent profile, the item remains
  visible and the first-use key notice does not repeat;
- the French Chromium first render and key flow expose the expected French
  shelf, key-notice, recovery-code, Copy and Close text.

The matrix intentionally closes and reopens the same persistent profile after
the snapshot interval. It does not claim abrupt-process power-loss durability;
that remains a separate drill. The matrix waits for the details route's Open
control to leave browser semantics before accepting viewer text, because Flutter
publishes semantics ahead of the route transition. WebKit automation is
browser-engine evidence, not physical Safari evidence.

## Focused product regressions

The focused viewer/file widget regression passed after the correction:

```text
flutter test test/app_test.dart \
  --plain-name 'a file is kept, opened, edited and deleted: phone, EN, light'
All tests passed!
```

(`/home/ubuntu/library-viewer-test-selectionarea-0150.log`)

The complete final Library widget suite passed 128/128
(`/home/ubuntu/library-flutter-test-0150.log`). New unsupported-isolation
widget regressions prove in English and French that `WebVaultUnsupportedFailure`
shows the shared copy and no start-fresh control. The existing unreadable-vault
regression still proves a real `WebVaultOpenFailure` offers confirmed recovery.
Root `flutter analyze` reported no issues in 15.3 s
(`/home/ubuntu/flutter-analyze-0150.log`).

## Playwright 1.66.1 non-regression evidence

The repository toolchain table, CI browser images and setup documentation now
pin Python Playwright 1.66.1. The corresponding Microsoft image tag
`mcr.microsoft.com/playwright/python:v1.66.1-noble` exists (`docker manifest
inspect` exit 0). Existing browser suites were rerun locally with that version:

```text
python3 apps/invest/test/browser_vault.py
Ran 22 tests in 6.741s
OK

python3 apps/invest/test/browser_vault_matrix.py
Ran 1 test in 4.799s
OK

python3 tool/test_cross_product_browser_isolation.py
Ran 2 tests in 6.941s
OK

python3 tool/test_own_transport_browser.py --browser chromium
cases: 25, failures: [], targetContacts: 0

python3 tool/test_own_transport_browser.py --browser firefox
cases: 25, failures: [], targetContacts: 0

python3 tool/test_own_transport_browser.py --browser webkit
cases: 25, failures: [], targetContacts: 0
```

(Logs `/home/ubuntu/browser-vault-pw166-0150.log`,
`/home/ubuntu/browser-vault-matrix-pw166-0150.log`,
`/home/ubuntu/browser-cross-isolation-pw166-0150.log` and
`/home/ubuntu/own-transport-*-pw166-0150.log`.)

## Final tree checks

The corrected production-shaped build log is
`/home/ubuntu/library-web-build-selectionarea-real-0150.log` (exit 0). The
final browser matrix log is `/home/ubuntu/library-browser-matrix-final-0150.log`
(exit 0). Final focused checks also passed:

```text
python3 -m py_compile apps/library/test/browser_app_matrix.py
python3 tool/ci_static_contracts_test.py
python3 tool/check_acceptance_index.py --matrix-only
python3 tool/test_acceptance_index.py
dart run tool/check_docs.dart
dart run tool/fr_review.dart --check
dart format --set-exit-if-changed (every changed Dart file)
```

(Logs `/home/ubuntu/ci-static-final-0150.log`,
`/home/ubuntu/acceptance-index-final-0150.log`,
`/home/ubuntu/acceptance-test-final-0150.log`,
`/home/ubuntu/docs-check-final-0150.log`,
`/home/ubuntu/fr-check-final-0150.log` and
`/home/ubuntu/dart-format-final-0150.log`.)

A complete platform gate run passed after the production-shaped browser build
and matrix (`/home/ubuntu/gates-0150-final.log`, exit 0, final marker
`== all gates passed`). It covers the Rust workspace, dependency-security
gates, documentation/generated-file checks, Flutter analysis and tests across
every app/package, browser speech tests and the cross-product
browser-isolation regression. The validation record, CI rule-input addition
and static-contract regression were finalized after that run; their focused
final-tree checks are the commands above.

## Documentation and acceptance state

`docs/wiki/Store-and-Encryption.md` now distinguishes unsupported browser
isolation from a genuinely unreadable vault. `docs/wiki/Library-App.md`
documents the fail-closed startup behavior, the text-viewer semantics shape,
and exactly what the automated engine matrix does and does not prove.
`docs/wiki/Invest-App.md` documents the same non-destructive unsupported-setup
boundary for Invest. `docs/wiki/Build-and-Toolchain.md` and `README.md` pin
Playwright 1.66.1 and explain the Firefox file-chooser harness reason.
`docs/review/french.md` and `.csv` were regenerated and are up to date at
6,012 strings.

ADR-0028-L218 remains partial, but no longer merely generic: validation 0150
provides automated release-WASM Chromium/Firefox/WebKit evidence for the
covered Library flow. Physical browsers/devices, installed-PWA behavior,
production deployment, large media, physical assistive technology and the rest
of Library's runtime matrix remain outstanding. ADR-0028-L312 likewise remains
partial; this validation does not decide or prove the free-allowance
commercial/scale questions.

No production deployment, production migration, merge, release authorization,
real member data access, physical screen reader claim or hosted-provider use
occurred.
