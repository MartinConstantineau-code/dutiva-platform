# ADR-0032: In the browser, the vault's key opens only with the passkey [superseded]

**Status:** superseded — retained for history.
**Superseded:** 2026-12-29; active successor(s): [ADR-0046](../../adr/0046-identity-privacy-security.md).
**Original status:** see the pre-migration revision; decision substance below is retained as history.
**Date:** 2026-11-26
**Deciders:** Martin Constantineau (founder)
**Applies to:** every app's `web/vault_store.js` and `web/passkey_lock.js`,
`packages/dutiva_web` (`openWebVault`), the app locks (`app_lock.dart`).
**Amends:** [ADR-0008](0008-web-apps.md), decision 3 (the lock in the
browser) and decision 5 (the vault between visits).

## Current reading

Proposed, not a platform-wide deployed encryption guarantee. Current enrollment/unlock separation and the Invest opt-in preview are distinct from general PRF rollout. A cold locked vault protected by PRF is different from a live tab whose core already has the key. Non-PRF authenticators retain the disclosed display-only lock. Migration, recovery and device-only data loss require explicit testing and acceptance before rollout.

The dated text below preserves decision history; later accepted amendments govern where they explicitly supersede earlier text.

## Context

- **What the lock does today.** `passkey_lock.js` asks the device's
  authenticator for the site's passkey with user verification, and the
  app opens when the browser returns a credential. The signature is never
  checked, and the vault's key (`vault_store.js`, `key()`) is unwrapped
  whether or not the lock was passed: a non-extractable AES-GCM key in
  IndexedDB unwraps it for any script on the site.
- **So:** the lock keeps out someone who picks up the open device, as a
  phone's lock screen does. It does not keep out someone with the
  browser's developer tools, or a script injected into the page, who can
  call `key()` directly. On a phone the lock and the key are closer:
  the Keystore or Keychain holds the key.
- **Until 2026-11-26** `unlock()` also made a new passkey whenever none
  was kept, so clearing the site's storage turned the lock into a
  formality. That is fixed (first step, below).

## Decision

1. **Enrolling and unlocking are separate** (built 2026-11-26). Turning
   the lock on calls `enroll()` (`deviceEnroll` in `app_lock.dart`),
   which makes the passkey. `unlock()` only asks for the kept one; with
   none kept the app stays locked, and the lock screen's "Sign out" is
   the way out, as on a device that can no longer unlock.
2. **With the lock on, the vault's key is wrapped by the passkey.** At
   enrolment the page asks the authenticator for the WebAuthn PRF
   extension's output for a fixed, per-site salt. HKDF-SHA-256 over it
   gives an AES-GCM key that wraps the vault's 32-byte key; the
   IndexedDB key is deleted. Each unlock asks for the PRF output again
   and unwraps the key in the same step: no passkey, no key, no vault.
3. **Turning the lock off** unwraps the key once more and wraps it again
   under a new non-extractable IndexedDB key, as today.
4. **Where PRF is missing** (an authenticator or browser without it), the
   lock stays as it is today, and the setting says the lock covers the
   app but does not seal the vault.
5. **Losing the passkey** loses the browser's copy of the vault, never
   the server's: the member signs in again and syncs. Entries not yet
   synced, and records kept on this device only, are lost with it. The
   setting says so when the lock is turned on.

## Consequences

- With PRF wrapping in use, the cold vault key is not unwrapped before
  successful authentication. This does not protect an already-open
  in-memory core or guarantee protection against arbitrary same-origin
  script execution while the vault is unlocked.
- An error in decision 2 can lose a vault, including device-only
  records. Build it with tests in a real browser (Chrome and Safari,
  platform authenticators and a security key) before it ships, and keep
  the old wrapping readable until the first successful unwrap under the
  new one.

## Build order

1. Separate enrolment from unlocking (done).
2. PRF wrapping behind a flag, on a preview deploy only; tested in Chrome,
   Safari and Firefox with a platform authenticator and a security key.
3. On by default for new enrolments; existing locks move to it at their
   next unlock.

## Invest preview

Build Invest on a separate test origin with the test backend settings:

```bash
tool/deploy_web.sh --build invest --vault-passkey-preview
```

The script passes `--dart-define=DUTIVA_VAULT_PASSKEY_PREVIEW=true`,
requires Invest to be rebuilt in the same run, and refuses a production
deploy. The flag is off by default. This uses the real browser vault,
so don't use `DUTIVA_PREVIEW`, which opens a sample portfolio in memory.

On a browser that returns a WebAuthn PRF result, the first successful
unlock stages a second wrapping alongside the IndexedDB wrapping. A later
unlock must open the staged wrapping before the IndexedDB key is removed
in the same transaction. A staged wrapping that cannot open is restaged
from the still-authoritative IndexedDB wrapping rather than trapping the
migration. Concurrent unlocks may stage or promote the same wrapping; an
identical concurrent write completes both gestures, while an erased or
re-created vault still fails closed. A cancelled unlock leaves the
previous wrapping and the encrypted portfolio intact. A passkey enrolled
without PRF may need to be re-enrolled. Without PRF, the browser keeps
its device wrapping and the settings describe the display-only lock.
Turning off a protected vault's lock requires its passkey and restores
the device wrapping.

On a cold start the protected vault waits for the passkey before opening
the core. The display lock on return to a live tab still covers the
already-open in-memory core. Physical platform authenticators and
security keys across browsers are still part of rollout validation.

Run `python3 apps/invest/test/browser_vault.py` with Python Playwright and
Chrome installed to exercise migration, cancellation, rollback, damaged
staged wrappings, concurrent unlocks, cold-start key exposure, turning off
the lock, and the fallback with a virtual authenticator.
