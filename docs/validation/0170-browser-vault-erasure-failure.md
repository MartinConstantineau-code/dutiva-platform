# Validation 0170: browser vault erasure-failure recovery

Date: 2026-12-21
Branch: `audit/dec-13-platform-remediation`

## Scope and gap

Issue #2 requires durable browser-vault recovery without misleading success.
The shared widget suite already proved that an injected recovery failure is
surfaced, and validation 0034/0157 proved write failure behavior. Validation
0168/0169 then proved confirmed recovery and unsupported-setup classification
in every compiled product shell. The missing browser evidence was the erasure
operation itself: if OPFS cannot remove the old vault, the member must see a
truthful failure, the unreadable bytes and wrapping key must remain intact,
and a later unforced retry must be able to complete recovery. If file removal
succeeds but key deletion fails, the partial state must likewise be truthful
and retryable rather than misreported.

That distinction matters because a successful-looking reset after a failed
erasure could leave old encrypted bytes behind while rotating the key or
reloading into a fresh state.

## Reproduction and root cause

Before implementation the cross-product compiled-shell matrix had no erasure
failure assertion:

```text
matrix erasure-failure assertion: 0
matrix localized failure copy: 0
widget-only erasure-failure coverage: 1
```

(`/home/ubuntu/repro-0170-missing-browser-erasure-failure.log`)

The root cause was missing browser integration evidence, not a newly
reproduced product defect. The shared recovery component already caught a
thrown reset and rendered `FrameText.startFreshBrowserFailed`; the missing
proof was that the real compiled browser shells preserve state and recover
when the browser storage operation fails.

## Implemented regression coverage

`tool/test_cross_product_browser_recovery.py` now makes the first confirmed
recovery attempt in every product/browser pair fail once at the browser storage
boundary. The harness replaces only
`FileSystemDirectoryHandle.prototype.removeEntry` in the current page so the
call returns a rejected `NoModificationAllowedError` promise. Vault bytes,
the wrapping-key record, the Dart recovery component and the remainder of the
browser storage stack still execute normally.

For each of the 24 product/browser pairs the matrix now requires:

1. the exact localized failure text in the persistent `flt-semantics` tree,
   not only Flutter's one-time live-region announcement;
2. the original unreadable vault bytes to remain exact;
3. the original wrapping-key fingerprint to remain exact;
4. restoration of the real `removeEntry` implementation; and
5. a second explicit confirmation to complete recovery, replace the key,
   avoid a plaintext SQLite header and reach the product's localized fresh
   screen.

A second drill covers the partial side-effect shape in Library in each browser
engine. It lets OPFS vault-file removal succeed, then makes the IndexedDB key
`delete` call throw. The matrix requires the truthful localized failure, the
vault file to be absent, and the original wrapping-key record to remain exact.
After the real `delete` implementation is restored, a new explicit confirmation
must complete recovery, rotate the key, create a ciphertext replacement vault and reach Library's
localized fresh screen. Library is the representative compiled shell for this
shared storage transaction shape: `tool/check_pwa.dart` requires every product's
`vault_store.js` copy to be byte-identical, and the per-product positive and
no-op failure paths remain covered in all 24 pairs.

The forced failure is harness control of the browser boundary, not product
evidence by itself. The passing assertions are the product evidence: no
misleading success, no state loss before erasure, and recovery by exact retry.

`tool/ci_static_contracts_test.py` now guards the forced failure installation
and restoration, exact bilingual failure copy, state-preservation assertions
and matrix wiring. `AGENTS.md` and the engineering wiki describe the broadened
evidence.

## Evidence

The first strengthened run
(`/home/ubuntu/cross-product-erasure-0170-first.log`) exposed a harness
locator defect, not a product defect: the exact failure text existed both in
persistent semantics and in Flutter's `flt-announcement-polite` live region,
so the unscoped strict locator resolved to two elements. The affected pairs
therefore stopped before their state/retry assertions. The locator is now
scoped to `flt-semantics`, which is also stronger evidence because it proves
the persistent accessible text rather than only the announcement.

The corrected direct two-test matrix passed in 155.476 s with `rc:0`
(`/home/ubuntu/cross-product-erasure-0170-second.log`):

```text
browser recovery coverage count: 24
browser unsupported setup coverage count: 24
```

Every one of those 24 recovery pairs included the forced OPFS removal failure,
exact byte/key preservation, localized persistent failure copy, and successful
unforced retry before the ordinary replacement assertions.

The focused partial-erasure drill then passed in 17.418 s with `rc:0`
(`/home/ubuntu/partial-erasure-0170-first.log`):

```text
browser partial erasure coverage count: 3
```

It covered Library in Chromium, Firefox and WebKit, with Firefox in French.

Final combined matrix evidence: the complete three-test matrix passed in
133.706 s with `rc:0` (`/home/ubuntu/cross-product-erasure-0170-combined.log`):

```text
browser recovery coverage count: 24
browser unsupported setup coverage count: 24
browser partial erasure coverage count: 3
```

Mutation evidence:

- The first static mutation rehearsal exposed a guard weakness: removing the
  matrix's `install_remove_failure(page)` invocation still passed because the
  contract matched the helper's definition rather than the call site
  (`/home/ubuntu/static-0170-mutation.log`, `mutationrc:0`). The static
  contract was corrected to require an actual call site rather than the helper
  definition.
- With that corrected contract, removing the OPFS failure installation made
  the static contract fail (`/home/ubuntu/static-0170-remove-mutation.log`,
  `mutationrc:1`). Removing the IndexedDB key-deletion failure installation
  also made it fail (`/home/ubuntu/static-0170-keydelete-mutation.log`,
  `mutationrc:1`).
- The matrix file was restored byte-identically after both rehearsals: SHA-256
  `720146c1608c252084360e9d20cc4fbd91450ab5eff972ae33544c5984ff7a16` before and
  after. The restored static contract passed 20/20
  (`/home/ubuntu/static-0170-current-restored.log`, `restoredrc:0`).

## Architectural assessment

No product rule, copy, binding surface, backend behavior or vault
implementation changed. The correction is validation coverage at the compiled
browser-shell/storage boundary. It preserves the architectural boundary that
only explicit confirmed recovery may erase a browser vault, while a failed
erasure must be truthful and retryable rather than misreported as success.

## Boundaries

- Chromium, Firefox and WebKit evidence is automated browser-engine evidence,
  not physical-device, physical Safari, trackpad/touch or assistive-technology
  evidence.
- The OPFS removal and IndexedDB key-deletion failures are deliberately
  injected at browser API boundaries. They prove product behavior for those
  failure shapes; they are not physical disk-full, browser-corruption or
  operating-system interruption drills.
- The shells use synthetic unreachable-loopback Supabase configuration. This
  is vault recovery evidence, not sign-in, sync, production deployment or
  member-data evidence.
- No production deployment, migration, merge, real member data or hosted AI
  provider was involved.

## Final tree checks

The final tree passed the canonical full gate sequence in
`/home/ubuntu/check-0170-gates.log` with `rc:0`, ending in
`== all gates passed`. That run included the cross-product release-WASM
matrix as a required gate; the matrix completed all three tests in 149.486 s
with recovery coverage count 24, unsupported-setup coverage count 24 and
partial-erasure coverage count 3. It also included Rust formatting, linting
and tests; product-feature composition; dependency-security policy;
browser-WASM, JPEG XL and local-voice gates; Flutter formatting, analysis and
tests across the apps and packages; browser-speech tests in real Chrome;
generated-artifact, wording, documentation, migration/static contract and PWA
checks; the copyable-text guard; and the other production-shaped browser
matrices.
