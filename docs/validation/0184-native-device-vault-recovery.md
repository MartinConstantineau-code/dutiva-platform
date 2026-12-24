# Validation 0184: native device-vault recovery

Date: 2026-12-22  
Status: complete

## Scope

Issue #2 requires durable vault recovery/reset UX in all eight apps without
silent deletion or misleading success. Browser recovery was already validated
in 0157 through 0173. This validation covers the separate native-device startup
path: an encrypted product database exists on disk, but the install's key
cannot open it (`FailureKind.storeLocked` / `wrong_key`). It does not claim
physical-device, OS-keychain, production or release evidence.

## Reproduction and root cause

A byte-precise pre-fix worktree at `37910c1f` was given one temporary widget
test per product. Each test booted the real app widget with
`Failure(kind: FailureKind.storeLocked, code: 'wrong_key')` and required the
`start-fresh-device` recovery action. All eight tests failed because the apps
fell through to their generic store errors and had no native recovery action:
`/home/ubuntu/prefix-device-vault-reproduction.log`, SHA-256
`d8a127cbed4d78a3ac58c06ce398a6d3a65b83e4224c78fc08e8d36b8d14ec63`.

The root cause was a missing architectural layer, not eight independent copy
mistakes: browser recovery existed in `dutiva_web`, but there was no shared
native recovery control, no fail-closed quarantine primitive, and no reboot
contract connecting a confirmed action to a fresh boot. The product apps
therefore treated an unreadable native store as an unrecoverable generic error.

## Implementation

The new `packages/dutiva_vault` package supplies three small pieces:

- `deviceVaultPath` validates a portable bare product database filename
  (including dot-segment and Windows device-name refusal) and resolves it
  under the platform application-support directory;
- `quarantineNativeVault` moves the database plus SQLite `-wal`, `-shm` and
  `-journal` sidecars into a freshly created sibling `.quarantined-…`
  directory, never deleting or overwriting them;
- `DeviceVaultRecoveryButton` and `DeviceVaultRecoveryScope` provide the
  confirmed bilingual action and reboot-only-after-quarantine contract.

`packages/dutiva_files` now has `createOwnerOnlyDirectoryExclusive`. On POSIX
its `mkdir(0700)` call is the atomic no-replace race boundary; an already
existing directory returns false, while a non-directory occupant or creation
failure fails closed. The quarantine loop uses that primitive so two attempts
cannot publish over one another.

All eight apps now wire their own product database path into recovery. Careers,
HR, Press, Ops, Sentinel and Invest use `DeviceVaultRecoveryScope`; Library
uses its existing boot-future replacement and requires both quarantine and
reboot wiring before showing the action; Wellness uses its existing restart
host and resolves the currently configured server-specific vault filename at
recovery time. Native recovery callbacks are explicitly null in browser
builds. Browser recovery behavior is unchanged.

The member-facing copy is bilingual and distinguishes quarantine from erasure:
unsynced or device-only data will not be in the new copy, the unreadable bytes
stay on the device, confirmation is required, cancellation changes nothing,
and a failure neither reboots nor claims success. New French strings are
marked self-authored and the French review inventory is regenerated.

## Focused regression evidence

`packages/dutiva_vault` passes six tests covering portable bare-filename
validation, exact database/sidecar byte
movement, owner-only quarantine mode on POSIX, repeated quarantines preserving
distinct `[1]` and `[2]` database copies, cancellation, reported failure, a
failed boot replaced by a successful boot only after quarantine, and no reboot
when quarantine fails (`/home/ubuntu/vault-test.log`, SHA-256
`5df54f95ba90b0e6153433ac5f7a4cc469c95b72276baf2662c0b441746548fc`).
`packages/dutiva_files` passes seven tests including exclusive
directory creation and POSIX `0700` verification
(`/home/ubuntu/files-test.log`, SHA-256
`a330868754dac5e6a3da6062d87240f0506e7cb689d4b59cc8cc61ba86eb8432`).

Every product app now has English and French widget evidence that a
`storeLocked` boot displays the native explanation and confirmed action. The
English drills verify cancellation does not invoke recovery and confirmation
does. Library additionally verifies quarantine-before-reboot counts, and
Wellness verifies the restart host reaches a second boot.

The focused app evidence passed 2/2 selected tests in Careers, HR, Press,
Ops, Sentinel, Invest and Library, and 4/4 selected device-copy/recovery tests
in Wellness (the broader Wellness selector also matched an existing sign-out
device-copy test). SHA-256 digests: Careers
`f2a843ec8ef385886e56cf0174f3d9a053d2c7e8283c59e800168e7e955adbcb`, HR
`2916a409f4e085ac804b4eb35a094d9a6b59bcc6a42538642c9c9bd002558162`, Press
`d722bf90e5f3f7cb0376315ef559dfc2f89f3a4563d1b8ae7defc669add9631d`, Ops
`4dc71b35f634efda3844394362be4b87554ddb678056bc731132053a38aae747`, Sentinel
`457b268b397d39b2141e13737490470100979ce903063636ceda33d6131f4c7c`, Invest
`610c4c58b8bb1107e3a2cafb8d1dd5a3ee6d8b092c9df4165d5c8f7b895cc528`, Library
`3dd15e63b006a5f1f8cda358706feadea84a295362d7d4115c65fdf0d5e78a6e`, Wellness
`c57e7b3922d29bb3aae8d8a2accfddb935b029f7952698c76947a1ef1665c97d`.

`python3 tool/ci_static_contracts_test.py` passes 31/31 and now requires the
workspace/package dependency wiring, every product database filename, browser
nulling of native callbacks, every `storeLocked` branch, Library's complete
quarantine-plus-reboot precondition, Wellness restart wiring, app regression
coverage, quarantine rename/no-delete behavior, and reboot ordering
(`/home/ubuntu/static-device-vault.log`, SHA-256
`51b66c3459b4cc5ad70c79f1c107d5cebad4ba7aceae557221242f019cd6909d`).

## Mutation evidence

Four targeted mutations were applied one at a time and every file was restored
byte-identically. Removing quarantine's rename, removing the pre-reboot
quarantine call, disabling Careers's `storeLocked` branch and removing
Wellness's restart call were each detected by the executable static contract
(`/home/ubuntu/mutations-device-vault.log`, SHA-256
`5e512b492f501e9ee68e4d2512fc9f816f65c1771bea0c1937f93274346c832e`;
`mutationrc:0`). These are wiring mutations; behavioral failure/reboot evidence
is in the focused Flutter tests above.

## Architectural assessment

Recovery is not a silent data deletion path. The active path is cleared only
after an explicit confirmation; the bytes remain in an owner-only quarantine
directory; and the product does not reboot when the move fails. The server is
not involved and no account data is erased. Product isolation is preserved:
each app passes only its own product database filename, Wellness resolves only
the currently selected Wellness server vault, and no keychain entries or file
containers are shared.

This is still not complete native-platform proof. File and widget behavior is
real Linux Dart/Flutter evidence, but the secure-element/keychain and physical
Android/iOS boot matrix remains a release prerequisite.

## Boundaries

- No production deployment, production migration, merge, hosted provider,
  member data or real device custody was involved.
- No physical-device or OS-keychain claim is made.
- Quarantine is a recovery preservation mechanism, not a supported member
  forensic-restore flow.
- The pre-fix reproduction worktree and its temporary tests were removed after
  the failure evidence was recorded.

## Final tree checks

Canonical `bash tool/gates.sh` on the final implementation tree passed with rc 0
and ended `== all gates passed` (`/home/ubuntu/gates-0184.log`, SHA-256
`d0da4c43688f222fb9e1590636b2b2fbcebd7cb51ae82dc132436fa06fce4d59`). The
run included Rust formatting/clippy/tests/product-feature composition/
dependency security/WASM/JPEG-XL/local voice, all Dart and Flutter package and
app checks, the real-Chrome voice suite, browser-vault matrices, cross-product
browser isolation, the production-shaped Library browser matrix, the Invest
browser preview matrix, the 24-pair cross-product recovery and save-retry
browser matrices, backend/static/generated-file contracts, documentation and
French review checks.

`git diff --check` passed. After this record was completed,
`dart run tool/check_docs.dart` was run again as a final record check.
