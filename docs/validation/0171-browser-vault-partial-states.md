# Validation 0171: browser vault historical partial states

Date: 2026-12-21  
Status: implemented; local controlled and full-gates evidence complete

## Scope

Issue #2 requires historical partial browser-vault states to fail closed
without automatic erasure or misleading success. Validations 0168–0170 proved
confirmed recovery, unsupported setup and erasure-failure recovery in compiled
product shells. The remaining evidence gap was the browser-side state in which
exactly one half of the durable vault pair survived:

1. valid ciphertext remains, but its wrapping-key record is missing;
2. a valid key remains, but the vault file is missing;
3. valid ciphertext remains, but the wrapping-key record is malformed.

The required behavior is not the same in every shape. Orphaned ciphertext must
be preserved byte-for-byte behind the recovery flow until the member explicitly
confirms replacement. With only a surviving key and no vault file, no
ciphertext exists to preserve or erase: the key must not rotate and no
destructive recovery action may appear. Whether that shape must also show a
non-destructive missing-copy warning is an unresolved product/UX decision; this
validation does not invent it.

## Reproduction and root-cause analysis

The first harness attempt used Library and removed the `library` wrapping-key
record while leaving valid ciphertext. Chromium, Firefox and WebKit all opened
Library instead of showing recovery (`/home/ubuntu/historical-partial-0171-first.log`,
151.008 s, one failure and three errors; coverage count 0).

That was a harness defect, not evidence that SQLCipher accepted a wrong key.
Library's store key is derived from the separate `library-items` key; the
product-named `library` key is only migration input for vaults written before
that derivation. This was already the documented core design in
`docs/wiki/Store-and-Encryption.md`. Direct probes confirmed the distinction:
removing only `library` left the effective derived-key input intact, while
removing both `library` and `library-items` produced the recovery screen with
the ciphertext hash unchanged (`/home/ubuntu/historical-both-keys-probe.log`).
Library therefore cannot represent the generic single-key partial-vault drill.

The corrected regression uses Wellness, whose vault uses exactly the shared
product-named key. A direct Wellness probe first confirmed the expected product
behavior: valid ciphertext plus a missing key produced the bilingual recovery
screen and preserved the exact ciphertext hash
(`/home/ubuntu/historical-wellness-probe.log`).

A second harness defect appeared in Firefox: after the first reset, navigating
directly away from the live app window to the harness-only `/blank` page timed
out (`/home/ubuntu/historical-partial-0171-second.log`). Historical key and
file loss are browser-restart shapes, so the drill now closes and relaunches the
persistent browser context before each storage mutation. That also keeps the
evidence independent of the open window's Web Lock and worker lifecycle.

## Implementation

`tool/test_cross_product_browser_recovery.py` now has a compiled-shell
historical-partial-state matrix in Wellness across Chromium, Firefox and
WebKit. For each browser it:

1. opens the production-shaped Wellness shell and waits for a real ciphertext
   vault;
2. closes and reopens the persistent browser profile;
3. deletes the key record, requires the localized recovery explanation,
   requires the vault hash to remain exact, and requires explicit confirmation
   before replacement;
4. removes only the vault file, requires the product to open without a
   destructive action, and requires the surviving key record to remain exact;
5. writes a malformed key record, requires the localized recovery explanation
   and byte-for-byte ciphertext preservation, and requires explicit confirmation
   before replacement.

Firefox runs in French; Chromium and WebKit run in English.

The validation-only `/blank` fixture serves the real `vault_store.js` without
starting an app, so storage mutations happen outside the product window. No
production server, member data or real encryption key is involved.

`tool/ci_static_contracts_test.py` now requires the three storage mutation
call sites, the Wellness single-key choice, the Library-key distinction, the
exact preservation assertions and the coverage counter, so removing the drill's
essential operations cannot silently keep the merge gate green.

`docs/wiki/Store-and-Encryption.md`,
`docs/wiki/Build-and-Toolchain.md` and `AGENTS.md` were updated in the same
change with the partial-state behavior and the Library key-scope distinction.

## Direct evidence

The focused corrected matrix passed in 41.135 s with `rc:0` on the final test
file (`/home/ubuntu/historical-partial-0171-final-focused.log`):

```text
browser historical partial covered: chromium/missing-key
browser historical partial covered: chromium/missing-vault
browser historical partial covered: chromium/malformed-key
browser historical partial covered: firefox/missing-key
browser historical partial covered: firefox/missing-vault
browser historical partial covered: firefox/malformed-key
browser historical partial covered: webkit/missing-key
browser historical partial covered: webkit/missing-vault
browser historical partial covered: webkit/malformed-key
browser historical partial coverage count: 9
```

A combined pre-final compiled-shell matrix passed all four tests in 202.871 s
with `rc:0` (`/home/ubuntu/cross-product-partial-0171-combined.log`): recovery
coverage count 24, historical-partial coverage count 9, unsupported-setup
coverage count 24 and partial-erasure coverage count 3. The only later test
change removed an over-strong assertion that no future non-destructive
missing-copy warning may exist; the final full-gates run remains the exact-tree
combined evidence.

Static contract evidence passed 20/20 before mutation rehearsal
(`/home/ubuntu/static-0171-second-current.log`, `rc:0`).

## Mutation evidence

Removing each essential storage mutation call site made the static contract
fail:

- `delete_key_record(page, product)`: `/home/ubuntu/static-0171-final-delete-key-mutation.log`,
  `mutationrc 1`;
- `remove_vault_file(page, product)`: `/home/ubuntu/static-0171-final-remove-vault-mutation.log`,
  `mutationrc 1`;
- `write_malformed_key_record(page, product)`: `/home/ubuntu/static-0171-final-malformed-key-mutation.log`,
  `mutationrc 1`.

The matrix file was restored byte-identically after the rehearsals: SHA-256
`5b1e3f70449bb3c124cb715457284344f7131c9a3c844c88cf67d5b925b2a2f3` before and
after (`/home/ubuntu/mutations-0171-final.log`). The restored static contract passed
(`/home/ubuntu/static-0171-final-restored.log`, `restoredrc 0`).

## Architectural assessment

No product rule, copy, binding surface, backend behavior or vault implementation
changed. The correction is regression evidence at the compiled browser-shell and
browser-storage boundary. It preserves the architectural rule that orphaned
ciphertext is never erased automatically, while absence of ciphertext alone is
not a destructive-recovery condition.

## Boundaries

- Chromium, Firefox and WebKit evidence is automated browser-engine evidence,
  not physical-device, physical Safari, trackpad/touch or assistive-technology
  evidence.
- The malformed key record is a deliberately written synthetic IndexedDB shape.
  It proves fail-closed behavior for that state; it is not proof against every
  browser corruption or implementation bug.
- Library's separate item-key custody and any erasure policy for item payload
  chunks remain outside this validation. This drill does not decide or implement
  that policy.
- Whether a surviving-key/missing-vault state should show a non-destructive
  missing-copy warning remains an unresolved product/UX decision. The regression
  proves only the independent technical requirements: no destructive action, no
  key rotation and no automatic erasure.
- The shells use synthetic unreachable-loopback Supabase configuration. This is
  vault recovery evidence, not sign-in, sync, production deployment or member-data
  evidence.
- No production deployment, migration, merge, real member data or hosted AI
  provider was involved.

## Final tree checks

Canonical `bash tool/gates.sh` passed on the exact final working tree
(`/home/ubuntu/gates-0171-0172-final.log`, `/home/ubuntu/gates-0171-0172-final.rc`,
`gatesrc:0`). The run ended with `== all gates passed`; its compiled
cross-product recovery matrix passed 4/4 tests in 178.924 s with recovery
coverage count 24, historical-partial coverage count 9, unsupported-setup
coverage count 24 and partial-erasure coverage count 3. The final log SHA-256
is `3f922d27a7881450ffaf63879236ba9475abc5fe92a358905c6da3591c501ee3`.
`dart run tool/check_docs.dart` also passed cleanly before that run on the
same documentation set.
