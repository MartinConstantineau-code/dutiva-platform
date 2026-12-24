# Validation 0168: cross-product release browser-vault recovery

Date: 2026-12-21
Branch: `audit/dec-13-platform-remediation`

## Scope and gap

Issue #2 requires browser evidence before release. Validation 0158 proved the
shared confirmed recovery path in Library's production-shaped release-WASM
browser shell. Validation 0159 then proved English/French unreadable-vault and
unsupported-setup integration in every product's widget suite, but explicitly
left per-product release-WASM browser shells outside its evidence. A product
could therefore regress startup ordering, its compiled shell configuration, or
its integration with the shared recovery path while the shared Library runtime
proof stayed green.

This validation closes that executable evidence gap for all eight product web
shells: Careers, HR, Invest, Library, Ops, Press, Sentinel and Wellness.

## Reproduction and root cause

Before implementation the repository had no cross-product compiled-shell
recovery matrix:

```text
matrix test MISSING
matrix build script MISSING
full-gates wiring MISSING
widget-only boundary documented True
```

(`/home/ubuntu/repro-0168-missing-cross-product-browser-recovery.log`)

The root cause was missing validation coverage, not a newly reproduced product
defect. A preparatory probe also showed why the matrix must build the exact
shell it tests: the then-current Invest `build/web` artifact had been produced
by the separate preview matrix and opened the preview book rather than the
ordinary vault path. That artifact was a harness/build-shape mismatch, not
product evidence. The matrix therefore rebuilds every product from current
source with release WASM, `/app/` base href, no preview define, and synthetic unreachable-loopback
Supabase configuration.

## Implemented regression coverage

`tool/cross_product_browser_recovery_matrix.sh` now builds all eight current
release-WASM web cores/applications with `/app/` base href and synthetic
unreachable-loopback Supabase configuration, then executes
`tool/test_cross_product_browser_recovery.py`. The build deliberately has no
preview define: a green run is evidence for the ordinary product vault path,
not a stale or preview artifact.

For every product/browser pair the matrix:

1. serves the product's own compiled shell behind an isolated loopback origin
   with the same cross-origin isolation shape as deployment;
2. writes synthetic invalid bytes into that product's OPFS vault before the
   app ever opens it;
3. opens the real app and requires the exact shared bilingual recovery copy
   (English in Chromium/WebKit, French in Firefox);
4. reads the wrapping-key record fingerprint;
5. opens the confirmation dialog and cancels it, requiring the invalid bytes
   and wrapping-key fingerprint to remain exact;
6. confirms recovery, waits through the real reload/core boot, and requires a
   replacement vault larger than the synthetic bytes;
7. requires the replacement vault not to carry a plaintext SQLite header;
8. requires a different wrapping-key fingerprint and no remaining recovery
   error; and
9. requires the product's own post-recovery sign-in/home copy in the active
   browser language, proving the compiled shell reached a usable product
   screen rather than only writing a core snapshot before another startup
   failure.

The matrix is wired into non-quick canonical full gates, and `AGENTS.md` lists
the same command. `tool/ci_static_contracts_test.py` now guards that wiring,
the complete product list, release-WASM build shape, synthetic server defines,
browser-language split and critical assertions.

`docs/wiki/Build-and-Toolchain.md` and
`docs/wiki/Store-and-Encryption.md` describe the new evidence accurately.

## Evidence

The first direct harness invocation failed before product evidence because it
omitted the repository Flutter toolchain from `PATH`
(`/home/ubuntu/cross-product-recovery-0168-first.log`). That is a harness
invocation error, not a product result.

The second invocation built all eight product shells and the matrix itself
passed all Chromium, Firefox and WebKit product subtests in 103.905 s. Its
wrapper then failed after the Python matrix because the shell script file was
edited while that same wrapper process was still executing it; Bash resumed at
a corrupted byte offset (`ery.py: command not found`). That wrapper corruption
was self-inflicted harness mishandling, not product evidence, so the clean
final wrapper rerun is the authoritative result.

A preliminary final-file probe in Chromium also passed Careers, HR, Invest and
Library before the full matrix (`/home/ubuntu/proto-cross-subset-0168.log`).
Post-reset product-screen probes informed the exact ready markers in English
(`/home/ubuntu/probe-cross-bodies-0168.log`) and French
(`/home/ubuntu/probe-cross-bodies-fr-0168.log`); both probes covered all eight
products.

Final clean matrix evidence:

- The clean incremental wrapper rerun completed `rc:0`
  (`/home/ubuntu/cross-product-recovery-0168-final-prelim.log`). Its matrix
  passed in 86.856 s, before explicit coverage printing and product-screen marker assertions
  were added.
- The final instrumented matrix passed in 84.481 s with `rc:0`
  (`/home/ubuntu/cross-product-recovery-0168-matrix-ready.log`). It printed
  `browser recovery covered` for every product in each browser and finished
  with `browser recovery coverage count: 24`: eight products times Chromium,
  Firefox and WebKit. Every pair included cancellation preservation, confirmed
  replacement, changed wrapping-key evidence, no plaintext SQLite header, no
  remaining recovery error, and the localized post-recovery product screen.

Mutation evidence:

- Removing Sentinel from the matrix's product tuple made the static contract
  fail with the exact complete-product assertion
  (`/home/ubuntu/static-0168-final-mutation.log`, `mutationrc:1`).
- The file was restored byte-identically: SHA-256
  `ca8123e5a2c40a61ee0291a8cb09aa00af03bf4e8ea7efc129e8975901d28109` before
  and after. The restored static contract passed 20/20
  (`/home/ubuntu/static-0168-final-restored.log`, `restoredrc:0`).

## Architectural assessment

The correction is validation coverage at the product-shell browser integration
layer. No product rule, binding surface, backend behavior, copy or vault
implementation changed. The shared recovery component was already designed for
all products; this matrix now proves each compiled product shell actually
reaches it, preserves data until confirmation, replaces only the affected
browser vault/key after confirmation, and returns the compiled shell to its
fresh product screen with a fresh encrypted core.

## Boundaries

- Chromium, Firefox and WebKit evidence is automated browser-engine evidence,
  not physical-device, physical Safari, trackpad/touch or assistive-technology
  evidence.
- Firefox runs the matrix in French and Chromium/WebKit in English. This is
  compiled-shell localization coverage of the shared recovery path, not a full
  product localization audit.
- The Supabase URL/key are synthetic loopback fixtures. The test proves vault
  recovery and fresh core startup before account use; it is not server sync,
  sign-in, production deployment or member-data evidence.
- Library item-payload erasure policy during vault recovery is outside this
  matrix; this test proves replacement of each product vault and its wrapping
  key only.
- No production deployment, migration, merge, real member data or hosted AI
  provider was involved.

## Final tree checks

Canonical full gates completed successfully in `/home/ubuntu/check-0168-gates.log`,
ending `== all gates passed` with `rc:0`. That final-tree run rebuilt all eight
current release-WASM product shells and passed the complete cross-product
browser recovery matrix in 89.633 s:

```text
browser recovery coverage count: 24
```

The gate sequence also passed the Library production-shaped browser matrix,
Invest browser preview and signed export matrices, browser-vault interruption
and isolation suites, Rust/Flutter/backend/generated/documentation/static
checks, dependency security checks, binding checks and all other canonical
non-quick gates. This validation record was completed after that runtime gate
run; no net product, harness or test-source content changed after it.
