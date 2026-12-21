# Validation 0169: cross-product release browser unsupported setup

Date: 2026-12-21
Branch: `audit/dec-13-platform-remediation`

## Scope and gap

Issue #2 requires every supported browser shell to distinguish an unsupported
browser/deployment setup from a corrupt encrypted copy. Validation 0159 proved
that distinction in every product's widget suite. Validation 0157/0158 proved
the browser behavior in Library's production-shaped release-WASM shell, and
validation 0168 proved confirmed unreadable-vault recovery in every product's
compiled shell. Before this validation, however, the cross-product compiled
matrix did not prove the other half of the fail-closed boundary: when
cross-origin isolation is absent, every product shell must say that nothing was
erased and must not offer destructive vault recovery.

That missing browser evidence mattered because a product shell could regress
startup ordering or failure classification even while its widget test and the
shared Library browser proof stayed green.

## Reproduction and root cause

Before implementation the cross-product matrix had no compiled-shell
unsupported-setup test or static wiring guard:

```text
matrix unsupported-setup test: 0
matrix unsupported catalogue assertion: 0
static unsupported wiring guard: 0
widget-only coverage present: 8
```

(`/home/ubuntu/repro-0169-missing-cross-product-unsupported-setup.log`)

The root cause was missing validation coverage, not a newly reproduced product
defect. The product rule already existed in shared web-vault startup and in
each app's failure rendering; the missing piece was executable proof in each
compiled release-WASM browser shell.

## Implemented regression coverage

`tool/test_cross_product_browser_recovery.py` now serves each already rebuilt
release-WASM product shell a second time without the cross-origin-isolation
headers. For every product in Chromium, Firefox and WebKit it:

1. verifies `window.crossOriginIsolated` is not true;
2. requires the exact localized unsupported-setup explanation (English in
   Chromium/WebKit, French in Firefox), including the explicit statement that
   nothing was erased; and
3. requires the destructive `Start fresh on this browser` / `Repartir à neuf
   sur ce navigateur` action to be absent.

The matrix prints one coverage line for every product/browser pair and ends
with `browser unsupported setup coverage count: 24`. It uses the same
current-source release-WASM builds produced by
`tool/cross_product_browser_recovery_matrix.sh`, so the positive recovery path
and the unsupported-setup boundary are evaluated on the same compiled shells.
The existing non-quick full-gates wiring therefore executes both halves without
a second product rebuild.

`tool/ci_static_contracts_test.py` now guards the unsupported-setup test, the
non-isolated server mode, the destructive-action absence assertion, exact
localized catalogue evidence and the explicit coverage count. `AGENTS.md` and
the engineering wiki describe the broadened matrix.

## Evidence

The first direct unsupported-setup matrix run passed all 24 product/browser
pairs in 36.007 s with `rc:0`
(`/home/ubuntu/cross-product-unsupported-0169-first.log`). It printed
`browser unsupported setup covered` for every product in Chromium, Firefox and
WebKit and finished with `browser unsupported setup coverage count: 24`.

Final combined matrix evidence: the complete two-test matrix passed in
123.321 s with `rc:0`
(`/home/ubuntu/cross-product-browser-0169-matrix-direct.log`). It passed both
`browser recovery coverage count: 24` and
`browser unsupported setup coverage count: 24` on the same compiled shells.

Mutation evidence:

- Renaming the unsupported-setup test away from the guarded regression name
  made the static contract fail with the exact missing-test assertion
  (`/home/ubuntu/static-0169-final-mutation.log`, `mutationrc:1`).
- The matrix file was restored byte-identically: SHA-256
  `f51c77ac7c2f7f2930e9a480c5f54c099a380ee8d472edd719318b9f9d183324` before and
  after. The restored static contract passed 20/20
  (`/home/ubuntu/static-0169-final-restored.log`, `restoredrc:0`).

## Architectural assessment

No product rule, copy, binding surface, backend behavior or vault
implementation changed. The correction is validation coverage at the compiled
product-shell browser integration layer. It closes the remaining negative-path
gap beside validation 0168: unsupported setup is non-destructive and explains
that nothing was erased, while an actually unreadable vault remains the only
path that may offer confirmed start-fresh recovery.

## Boundaries

- Chromium, Firefox and WebKit evidence is automated browser-engine evidence,
  not physical-device, physical Safari, trackpad/touch or assistive-technology
  evidence.
- Firefox runs in French and Chromium/WebKit in English. This proves compiled
  shell localization of this boundary; it is not a complete product
  localization audit.
- The product shells use synthetic unreachable-loopback Supabase configuration.
  This is startup/failure-classification evidence, not sign-in, sync,
  production deployment or member-data evidence.
- The unsupported-setup drill proves absence of the destructive action in the
  browser semantics exposed to automation. It does not replace physical
  assistive-technology validation.
- No production deployment, migration, merge, real member data or hosted AI
  provider was involved.

## Final tree checks

Canonical full gates completed successfully in `/home/ubuntu/check-0169-gates.log`,
ending `== all gates passed` with `rc:0`. That final-tree run rebuilt all eight
current release-WASM product shells and passed the complete two-test matrix in
118.379 s:

```text
browser recovery coverage count: 24
browser unsupported setup coverage count: 24
```

The gate sequence also passed the Library production-shaped browser matrix,
Invest browser preview and signed export matrices, browser-vault interruption
and isolation suites, Rust/Flutter/backend/generated/documentation/static
checks, dependency security checks, binding checks and all other canonical
non-quick gates. This validation record was completed after that runtime gate
run; no net product, harness or test-source content changed after it.
