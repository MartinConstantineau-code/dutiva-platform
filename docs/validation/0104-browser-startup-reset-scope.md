# Validation 0104: browser startup reset scope

## Defect reproduction

Invest's browser recovery action was scoped too broadly. With
`resetDeviceCopy` available for the passkey-protected browser vault, a boot
future completed with an unrelated `StateError('network unavailable')` still
rendered the destructive `start-fresh` action. The added pre-fix regression
failed exactly there:

```text
Expected: no matching candidates
Actual: _KeyWidgetFinder:<Found 1 widget with key [<'start-fresh'>]>
```

That contradicted the recovery boundary: an unrelated startup failure is not
evidence that the encrypted browser copy is unreadable, and must never be
presented as permission to erase it.

## Root cause

`apps/invest/lib/main.dart` distinguished `WebVaultOpenFailure` when choosing
the vault name, but its fallback recovery branch still passed
`widget.resetDeviceCopy` for every other startup error. `_BootError` then
correctly rendered the destructive action because a reset callback and vault
name were present.

## Correction

The recovery callback is now present only for `WebVaultOpenFailure`. Other
startup failures keep their ordinary error copy and recovery-specific actions
such as open-elsewhere takeover, but no browser-vault erasure action. The
positive `WebVaultOpenFailure` path still uses the injected passkey reset or
the shared browser reset.

## Regression and related-functionality evidence

Before the correction, the new regression failed as quoted above. After it:

- `flutter test test/app_test.dart --plain-name 'an unrelated startup failure never offers browser vault erasure'`: passed 1/1.
- `flutter test test/app_test.dart --plain-name 'an unopened browser copy offers a confirmed fresh start'`: passed 1/1, proving the real vault-open failure path still offers confirmed recovery.
- `dart format --set-exit-if-changed lib test` in `apps/invest`: 71 files, 0 changed.
- `dart run tool/check_docs.dart`: clean across 269 Markdown files.
- The final tree passed the complete `tool/gates.sh` sequence, ending `== all gates passed`. Relevant evidence inside that run: workspace Rust 1102/1102 counted tests with 6 pre-existing ignored; Invest Flutter 183/183 including both recovery-scope regressions; dependency security (`cargo deny advisories bans sources`), feature composition, workspace Clippy, WASM Clippy, generated catalogues, backend static contracts, application/package tests and real-Chrome browser speech all passed before the final success line.

## Boundary

This is widget-level recovery-scope evidence. It does not by itself prove a
real corrupted SQLCipher browser vault, physical-browser IndexedDB/OPFS
failure, passkey hardware, eviction or installed-PWA behavior. Those remain
covered only where their separate validation records say so.
