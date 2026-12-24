# Validation 0173: browser vault durable-save retry

Date: 2026-12-21  
Status: complete; focused matrix, mutation evidence and canonical full gates passed

## Scope

Issue #2 requires a durable browser-vault save failure to be visible, truthful
and retried in every product. Validation 0157 proved the shared warning in a
Library browser shell. The remaining cross-product gap was to prove the same
behavior in every compiled product shell and browser engine, and to verify that
the retried bytes survive a later tab close/reopen.

While building that evidence, the browser drill exposed a separate defect in
the shared keeper: every browser reopen rewrote the vault even when the memory
snapshot was byte-identical to the durable copy just restored. That redundant
write did not change the durable state but widened the interruption window on
every startup.

## Reproduction and root cause

The pre-fix WebKit/Press probe in
`/home/ubuntu/rewrite-probe-0173-before.log` reproduced the redundant write
twice. In both runs the vault hash was exact before tab close, after close and
after reopening, but the new page still attempted `press.vault` (`attempts_after
['press.vault']`).

A five-run WebKit probe (`/home/ubuntu/debug-webkit-press-save.log`) showed why
this matters. In one run the exact vault was still present after tab close, but
a read immediately after the new app navigation transiently saw no vault file:
the new app's unnecessary initial rewrite was in progress. A delayed control
(`/home/ubuntu/debug-webkit-press-save-delayed.log`) saw the same exact hash in
three of three runs. This was not evidence of vault loss; it was evidence that
the redundant rewrite created an avoidable read/write interleaving.

The root cause was session-local keeper state. `_Keeper._saved` started empty
in every page, so the first keeper pass wrote even when `snapshot(core)` was
identical to the bytes that `openProductWebVault` had just restored.

## Implementation

`packages/dutiva_web/lib/src/web_vault_web.dart` now passes the restored bytes
to the keeper. On the first pass, before any write failure, the keeper compares
the current memory snapshot with those bytes. If they are byte-identical, it
records the current change count and does not rewrite the vault. A fresh,
missing or changed vault still writes immediately. Once any write has failed,
even an unchanged snapshot is written again because the durable copy's state is
uncertain.

`tool/test_cross_product_browser_recovery.py` now drives all eight compiled
product shells in Chromium, Firefox and WebKit. For each product/browser pair
it:

1. installs an OPFS `createWritable` failure before the first vault write;
2. requires the exact localized persistent warning in Flutter browser
   semantics, plus Chromium accessibility-tree evidence;
3. requires the failed write to leave no partial vault bytes;
4. restores writes, requires the warning to clear and the retried vault to be
   ciphertext;
5. closes the tab, opens a new tab, requires the product screen and exact
   byte-for-byte vault hash, and requires no unnecessary rewrite attempt.

Firefox runs in French; Chromium and WebKit run in English.

`tool/ci_static_contracts_test.py` now requires the test, failure injection,
localized copy lookup, accessibility assertion, exact tab-reopen preservation,
no-unnecessary-rewrite assertion and coverage counter.

The post-fix WebKit/Press probe in
`/home/ubuntu/rewrite-probe-0173-after.log` retained the exact hash in both
runs and made no rewrite attempt (`attempts_after []`). The package format,
analysis and unit suite passed in `/home/ubuntu/dutiva-web-0173-unit.log`;
final analysis after the write-failure guard passed in
`/home/ubuntu/dutiva-web-0173-analyze-final.log`.

## Focused matrix evidence

`bash tool/cross_product_browser_recovery_matrix.sh` rebuilt every product's
release-WASM browser core/application from the implementation tree and passed in
866 s with `matrixrc:0` (`/home/ubuntu/cross-product-save-retry-0173-matrix.log`).
This focused rehearsal preceded the final `_writeFailed` success-reset line; it
was implementation evidence, not exact-final-tree evidence.
The Python matrix passed 5/5 tests in 301.459 s. Coverage counts were:
confirmed recovery 24, historical partial states 9, unsupported setup 24,
partial erasure 3 and durable-save retry 24. Every product/browser pair in the
new save-retry drill appeared in the log, including the French Firefox copies.
The matrix log SHA-256 is
`8777455963a0877b8d264ab114bb274df841742e0d524f90c92b2dc39fa53ec4`.

## Mutation evidence

Removing each essential regression operation made the static contract fail:

- `install_vault_write_failure(context)`:
  `/home/ubuntu/static-0173-install-mutation.log`, `mutationrc 1`;
- restoring writes with `localStorage.setItem(..., '0')`:
  `/home/ubuntu/static-0173-restore-write-mutation.log`, `mutationrc 1`;
- the no-unnecessary-rewrite assertion:
  `/home/ubuntu/static-0173-rewrite-assert-mutation.log`, `mutationrc 1`.

The matrix file was restored byte-identically after every rehearsal: SHA-256
`f478cdd383c30c04ad46097982881a382d8765ecad662e1aab0874d170659da7` before and
after (`/home/ubuntu/mutations-0173.log`), with `restoredrc 0` after each
restore.

## Architectural assessment

The correction is at the shared browser-vault keeper layer, not in any product
UI. It preserves the architecture that applications never reimplement vault
persistence rules. The regression evidence uses the real compiled release-WASM
shells, browser OPFS/IndexedDB implementations and product-localized user
interface.

## Boundaries

- Chromium, Firefox and WebKit evidence is automated browser-engine evidence,
  not physical-device, physical Safari, trackpad/touch or assistive-technology
  evidence.
- The forced OPFS write failure is synthetic. It proves retry and truthful
  presentation for that failure class, not every browser storage corruption or
  implementation bug.
- The matrix uses synthetic unreachable-loopback Supabase configuration. It is
  vault persistence evidence, not sign-in, sync, production deployment or
  member-data evidence.
- No production deployment, migration, merge, real member data or hosted AI
  provider was involved.

## Final tree checks

The canonical `tool/gates.sh` run on the exact final implementation tree passed
with `gatesrc:0` and ended `== all gates passed`
(`/home/ubuntu/gates-0173-final.log`, SHA-256
`115624183934ccf6bd0eb9f57b001d450db30efc279aa24373096248f0f38b5e`). Its
cross-product matrix passed 5/5 tests in 313.229 s on the exact final code,
including the `_writeFailed` success-reset behavior, with coverage counts:
confirmed recovery 24, historical partial states 9, unsupported setup 24,
partial erasure 3 and durable-save retry 24.
