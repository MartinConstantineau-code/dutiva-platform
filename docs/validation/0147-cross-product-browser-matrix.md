# Validation 0147: cross-product browser isolation matrix

Date: 2026-12-20

## Scope

This validation extends validation 0140's real-browser product-namespace probe
from Chromium-only execution to Chromium, Firefox and WebKit persistent
profiles. The probe still deliberately places Invest, hosted Wellness and an
own-server Wellness vault in one synthetic origin. That is stricter than normal
deployment for the storage-keying mechanism: distinct product vault names must
not share bytes or wrapping keys even without the deployed origin boundary.

The bytes and keys are synthetic. This is browser storage evidence only, not
physical-device, compiled-artifact, production-origin, backend authorization
or deployment evidence.

## Reproduction and root cause

Before implementation, the harness reproducibly had no multi-browser positive
matrix:

```text
firefox positive probe: MISSING
webkit positive probe: MISSING
matrix loop: MISSING
```

The first expanded execution then failed before Firefox launched because this
VM lacked the pinned Playwright Firefox binary. The existing Invest browser
matrix likewise could not launch its default Chromium binary. Those were local
toolchain gaps, not product evidence and not browser failures. The pinned
Playwright 1.65.3 Firefox and Chromium binaries were installed; WebKit was
already present. The CI job already uses the matching pinned Playwright image,
so no dependency version or product configuration was changed.

The root cause of the verification gap was that the cross-product harness
launched only Chromium. No live product isolation defect was found.

## Implemented correction

`tool/test_cross_product_browser_isolation.py` now runs the positive isolation
probe in Chromium, Firefox and WebKit. Chromium still honors `CHROME_BIN` when
supplied and otherwise uses Playwright's pinned Chromium; CI and local runs can
therefore use the same test. The mutation probe remains Chromium-based because
its purpose is to prove the assertions are sensitive to a shared-file/shared-key
implementation, not to test three copies of the same mutation.

For each browser, the positive probe still proves:

- Invest, hosted Wellness and own-server Wellness receive distinct 32-byte
  wrapping keys;
- exact synthetic vault bytes survive a browser page reload in each namespace;
- those keys survive the same reload unchanged;
- hosted Wellness targeted erasure removes its bytes and key record;
- Invest and own-server Wellness bytes and keys remain exact and unchanged;
- erased hosted Wellness bytes do not resurrect after another reload.

## Regression evidence

After installing the missing pinned browser binaries, the canonical local
browser-shaped invocation passed:

```text
env CHROME_BIN=/home/ubuntu/.local/bin/google-chrome python3 tool/test_cross_product_browser_isolation.py
Ran 2 tests in 6.168s
OK
```

The CI-shaped invocation without `CHROME_BIN`, using Playwright's pinned
Chromium, also passed:

```text
python3 tool/test_cross_product_browser_isolation.py
Ran 2 tests in 6.061s
OK
```

The pre-existing Invest vault browser matrix was then executed locally for the
first time in this VM rather than assumed green. It passed:

```text
python3 apps/invest/test/browser_vault_matrix.py
Ran 1 test in 3.800s
OK
```

That test loops Chromium, Firefox and WebKit persistent profiles and proves
vault bytes/key reload, targeted erasure without resurrection, and replacement
key generation. Python compilation of the changed cross-product harness passed.

The complete canonical platform gates passed on the final tree
(`/home/ubuntu/gates-0147.log`, exit 0). Their output included the expanded
cross-product browser matrix:

```text
== env CHROME_BIN=/home/ubuntu/.local/bin/google-chrome python3 tool/test_cross_product_browser_isolation.py
Ran 2 tests in 6.729s
OK
== all gates passed
```

The final tree also passed `dart run tool/check_docs.dart` (`clean (312
Markdown files)`) and `git diff --check`.

## Boundary

This validation proves real browser storage-key behavior in persistent browser
profiles with synthetic bytes. It does not prove physical Android/iOS keychain
or app-container behavior, compiled artifacts, production deployment origins,
service-worker scope headers, backend authorization, live database isolation,
or the HR/Careers documented shared-backend exception. Production project,
deployment and live-infrastructure inspection remain separate release gates.
No production deployment, migration, merge or release authorization occurred.
