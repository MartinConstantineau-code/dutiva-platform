# Validation 0035 — browser-vault compatibility matrix smoke

## Gap

Browser-vault regression was Chromium-only. The release matrix still lacked
executable evidence that the same OPFS vault bytes and IndexedDB-wrapped vault
key survive reload and erase correctly in the other two browser engines used
by the supported browser matrix.

## Drill and harness finding

A loopback probe against the pinned Playwright browser image showed:

- Chromium: synthetic bytes `1,2,3` saved and reloaded exactly.
- Firefox: synthetic bytes `1,2,3` saved and reloaded exactly.
- WebKit ephemeral profile: `navigator.storage.getDirectory` was present, but
  every OPFS operation failed as an unknown transient error.

A persistent WebKit profile, closer to normal browser storage, completed the
same operation successfully. The matrix regression therefore uses persistent
profiles for all engines and records this harness distinction rather than
mistaking the ephemeral-profile failure for Safari evidence.

## Implemented verification

`apps/invest/test/browser_vault_matrix.py` now runs one no-skip browser-matrix
test across Chromium, Firefox and WebKit. In each engine it verifies:

1. the OPFS storage API is present;
2. the wrapped vault key is created with 32 bytes;
3. deterministic vault bytes save and reload exactly after navigation;
4. the same wrapped key survives reload;
5. `forget` removes the vault bytes and the IndexedDB wrapped-key record;
6. after another navigation the bytes and key record are still absent, so
   nothing silently resurrects them;
7. a replacement key differs from the forgotten key.

The scoped shared-runner `browser-vault` job now executes both the existing
WebAuthn/passkey suite and this matrix smoke whenever the vault surface or its
tests change.

## Evidence

Inside the pinned `mcr.microsoft.com/playwright/python:v1.65.3-noble` image,
with synthetic loopback content only:

- `python3 apps/invest/test/browser_vault.py`: 22/22 tests passed in
  3.862 seconds.
- `python3 apps/invest/test/browser_vault_matrix.py`: 1/1 test passed in
  27.926 seconds, covering Chromium, Firefox and WebKit subtests without skips.
  The longer elapsed time includes first browser launches in the fresh
  disposable container; every engine completed.

No production service, member data or deployment was involved.

## Boundary

Playwright WebKit is not Safari on iOS/macOS hardware. This smoke does not
prove real browser eviction, quota behavior outside Chromium, passkey/WebAuthn
behavior outside Chromium, persistent storage prompts, installed-PWA behavior
or physical-device compatibility. Those remain release-evidence items.
