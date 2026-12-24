# Validation 0140: cross-product isolation boundaries

Date: 2026-12-20

## Scope

ADR-0002 forbids a shared private keychain, session or data container between
Dutiva apps. This validation makes part of that boundary executable in the
platform repository:

1. Android application ids must be unique per product and no Android manifest
   may use `sharedUserId`;
2. iOS application bundle ids must match each product's exact reviewed
   identity, and source-controlled entitlements/project capability markers
   must not enable keychain sharing, app groups or shared iCloud/ubiquity
   containers;
3. every browser core adapter must use its product-scoped vault name;
4. Wellness's member-owned-server browser vaults must remain Wellness-prefixed
   rather than using a cross-product namespace;
5. service-worker cache names must be product-scoped and must not reference a
   foreign product cache prefix; and
6. real browser storage must keep Invest, hosted Wellness and own-server
   Wellness vault bytes/keys separate across reloads and targeted erasure.

No live violation was found in the current source tree. This slice is therefore
a regression boundary and verification record, not a claim that a pre-existing
cross-product container defect was corrected.

## Reproduction and mutation evidence

`tool/test_cross_product_browser_isolation.py` deliberately runs three vault
names in one browser origin: `invest`, `wellness` and `wellness-deadbeef`.
That is stricter than deployment for the storage-keying mechanism itself,
because deployed products normally receive separate origins. If distinct names
still share one file or wrapping-key record, the probe can observe the
collision directly.

The browser harness also serves a deliberately mutated `vault_store.js` in
which every vault name maps to `shared.vault` and every wrapping-key record
to one shared IndexedDB database. That mutation reproduces the failure: the
exact byte/key isolation matrix no longer holds. The unmodified source passes
the same probe.

## Implemented regression boundary

`tool/check_cross_product_isolation.py` scans the source-controlled native and
browser boundaries for all eight products. `tool/cross_product_isolation_test.py`
proves the scanner detects shared Android user ids, wrong or repeated
application ids, wrong or foreign iOS application bundle ids, shared iOS
keychain/app-group entitlements, foreign browser vault product bindings,
foreign service-worker cache prefixes and removal of Wellness's product
prefix for own-server vaults. It also proves ordinary iOS associated-domain
and push entitlements remain allowed.

Both checks are required in `tool/gates.sh` and in the shared-runner static
contract job. The real-browser namespace probe is required in `tool/gates.sh`
and in the browser-vault CI job. `tool/ci_static_contracts_test.py` now
verifies that the contracts remain executable merge gates rather than optional
documentation.

## Regression evidence

Focused validation passed:

```text
python3 tool/check_cross_product_isolation.py
cross-product isolation static contracts passed for 8 products

python3 tool/cross_product_isolation_test.py
Ran 10 tests ... OK

python3 tool/test_cross_product_browser_isolation.py
Ran 2 tests ... OK

python3 tool/ci_static_contracts_test.py
Ran 10 tests ... OK
```

The final platform-wide `tool/gates.sh` run in this worktree ended
`== all gates passed`, including the real-browser cross-product namespace probe
inside the required gate sequence.

The real-browser positive probe saved distinct byte sequences under Invest,
hosted Wellness and own-server Wellness names, reloaded the browser page,
observed all three exact sequences intact, erased only hosted Wellness, reloaded
again, and observed Invest and own-server Wellness still intact while hosted
Wellness was empty. It also observed three distinct 32-byte vault keys,
unchanged across reload; after targeted erasure only the hosted Wellness key
record was gone, while the Invest and own-server Wellness keys remained
unchanged. The shared-file/shared-key mutation visibly broke byte or key
isolation as intended.

## Boundary

This validation proves source-controlled configuration and real Chromium
storage-key behavior with synthetic bytes. It does not prove physical Android
or iOS device behavior, compiled artifacts, production deployment origins,
service-worker scope headers, backend authorization, database isolation or the
HR/Careers documented shared-backend exception. The ADR-0030 shared public
model store remains a separate explicit exception and is not treated as a
private data container. Browser matrix evidence for other browsers remains in
the browser-vault validations; this new namespace probe was executed in
Chromium.
