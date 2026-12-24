# Validation 0034 — browser-vault quota failure

## Gap

The browser vault already treated a failed save as persistent state in the
shared keeper UX, but the release matrix lacked real-browser evidence for the
underlying OPFS write failure: whether an over-quota replacement could destroy
the previously committed encrypted vault copy.

## Reproduction drill

A real Chromium page loaded `apps/invest/web/vault_store.js` from a loopback
static server. The drill saved a deterministic 32-byte vault, used Chromium's
`Storage.overrideQuotaForOrigin` DevTools command to constrain the loopback
origin to 1024 bytes, then attempted an 8192-byte replacement.

Observed behavior:

```text
save big QuotaExceededError:The operation failed because it would cause the application to exceed its storage quota.
load len 32
```

The original bytes remained readable after the refused replacement. A small
replacement also succeeded under the same constrained quota, showing that the
refused large write did not leave a quota-consuming temporary copy. Resetting
the quota override allowed a larger later save to succeed. No product source
change was required because the browser's transactional OPFS writable behavior
already preserved the committed copy and cleaned the failed write.

## Regression evidence

`apps/invest/test/browser_vault.py` now includes
`test_quota_failure_preserves_the_previous_vault_and_recovers`, which verifies:

1. a 32-byte vault save/load succeeds before pressure;
2. an 8192-byte replacement under the 1024-byte origin quota fails as
   `QuotaExceededError`;
3. the exact original 32 bytes remain intact;
4. a small deterministic replacement still saves and reloads exactly under the
   same constrained quota;
5. after resetting the quota override, a deterministic 64-byte replacement
   saves and reloads exactly.

Full real-Chromium vault regression after the addition: 22/22 tests passed in
6.076 seconds, including the WebAuthn/passkey, reset/race, locking, handoff and
key-replacement cases. No production data, service or deployment was involved.

## Boundary

This is Chromium evidence only. Safari/Firefox quota behavior, physical-device
eviction under real disk pressure and browser-compatibility matrix execution
remain separate release evidence. The test uses synthetic bytes, not a real
vault or member data.
