# Validation 0186: owner-only atomic publication and durability

Date: 2026-12-22  
Status: in validation; focused implementation evidence passed, final gates pending

## Scope

Validation 0102 created the shared owner-only file boundary for plaintext
exports, decrypted viewer copies and sealed Library bytes. Issue #2 also
requires durable persistence and interruption evidence. This validation covers
the two remaining native-file primitives in that boundary: atomic no-replace
publication and explicit file/directory durability. It is Linux and disposable
loop-device evidence, not physical-device, power-loss, production or
every-filesystem proof.

## Reproduced defect

A deterministic hidden-target probe ran against the pre-fix implementation at
commit `32ba2dbd`. The target existed throughout the probe, while LD_PRELOAD
made the two userspace existence checks observe `ENOENT`. The final ordinary
`renameat` still replaced it: the probe returned success and the target bytes
changed from `attacker` to `secret`
(`/home/ubuntu/owner-race-prefix.log`, SHA-256
`974161f46e8cdb90d216ae4afb5aeaa70576153ee999046ff36a0d8df79efe52`).

The same source inspection showed a second durability gap: string/byte writes
could receive one file flush only when callers remembered `flush: true`,
stream writes had no explicit synchronization at all, and no write fsynced
the containing directory after publication.

## Root cause

POSIX rename is atomic as a replacement, but it does not implement the
required no-replace decision. Checking whether the target exists first and
renaming afterward splits the decision from publication. The write boundary
also relied on Dart convenience flush behavior rather than making durability
part of the security boundary for every byte/string/stream caller.

## Implemented corrections

- No-replace publication now happens inside the filesystem operation. Linux
  uses `renameat2(..., RENAME_NOREPLACE)`; systems without that operation use
  the POSIX hard-link publication pattern, where `link` either creates the
  final name atomically or fails with `EEXIST` and the temporary name is then
  unlinked.
- File contents are explicitly fsynced before publication for byte, string
  and stream writes, independently of the caller's Dart flush flag.
- The containing directory is fsynced after publication and temporary-name
  cleanup before success is returned.
- A post-publication failure in the no-replace path best-effort unlinks only
  the file this operation published; replacement writes never delete an
  existing target after uncertainty.
- The disposable owner-file loop harness now has deterministic hidden-target
  race regression, syscall-level `renameat2`/fsync evidence, and an ext4
  disk-full fail-closed regression. It is wired into non-quick full gates.
- The pre-existing native vault snapshot block-device harness is wired into
  non-quick full gates rather than remaining manual-only.

## Focused regression evidence

`packages/dutiva_files` formatted cleanly, `flutter analyze` reported no
issues, and all 7 package tests passed after the implementation change.

The disposable owner-file loop harness passed 4/4 tests
(`/home/ubuntu/filesystem-0186.log`, SHA-256
`892843a7c278924a35e66b5c4d1f6ab036ec150548adae4b035cbced854df55c`):

- ext4 write bytes were exactly `secret` with mode `0600`;
- syscall tracing observed `renameat2(..., RENAME_NOREPLACE)` and at least
  the file-content plus parent-directory fsyncs;
- the deterministic hidden-existing-target drill returned failure, preserved
  the pre-existing `attacker` bytes and left no `.dutiva-` temporary name;
- filling the ext4 image made the write fail closed with no target or partial
  temporary file;
- vfat still failed closed because owner-only modes cannot be represented.

The pre-existing native vault snapshot block-device harness passed 5/5 tests
(`/home/ubuntu/vault-blockdevice-0186.log`, SHA-256
`f2be578461a0dc05030f873d97a157dbc38448f5e01c63613ce5b0c30424830e`), covering
exact ext4 bytes/mode, vfat fail-closed behavior, disk-full cleanup,
interrupted-restore retry and preservation of an existing vault. It is now
executed by full gates rather than remaining manual-only.

`python3 tool/ci_static_contracts_test.py` passed 32/32 tests.

## Mutation evidence

`/home/ubuntu/owner-mutations.log` (SHA-256
`f667a9cea850a2bd37bbf4bbba86a88841b4032e9dc91ea53583b9efc6faec12`) records
three targeted mutations. Every mutation was detected and both mutated source
files were restored byte-exactly:

1. Changing `RENAME_NOREPLACE` to ordinary replacement made the hidden-target
   regression fail because the probe returned success and replaced the
   pre-existing target.
2. Removing the explicit pre-publication content fsync made the syscall
   regression fail.
3. Removing the owner-file filesystem harness from full gates made the static
   gate-wiring contract fail.

## Architectural assessment

The security boundary is now the filesystem operation rather than a userspace
check. POSIX creation still creates sensitive temporary bytes owner-only in
the same operation; vfat still fails closed because owner modes cannot be
verified there. Mobile sandbox and Windows ACL behavior is unchanged. Browser
callers continue using memory/OPFS and never reach this implementation.

## Boundaries

- No production data, service, deployment, migration or merge was involved.
- This is not power-loss proof. Fsync ordering reduces the loss window and is
  syscall-observed; it cannot prove device/controller behavior.
- macOS uses the hard-link fallback in source but was not executed here.
- Windows and mobile platforms continue to rely on profile/sandbox ACLs for
  the non-POSIX path.
- The loop-device drills cover ext4 and vfat only, not every filesystem.

## Additional harness defect exposed by full gates

The first canonical full-gates run reached the production-shaped Library
browser matrix and exposed a fixed-time harness race, not a product assertion
failure: the keyboard-copy drill could send Control+C before Flutter had
committed the selection frame, leaving the previous recovery-key clipboard
contents. The drill now waits for committed browser frames around focus and
selection, sends the keyboard copy action once, and observes the asynchronous
clipboard publication without retrying or weakening the action. The focused
production-shaped Chromium/Firefox/WebKit matrix then passed 4/4 tests
(`/home/ubuntu/library-browser-keyboard-fix.log`, SHA-256
`d58233fc2e1a71fe5bbd660538e6e2fef30e7432cbe6c525975e4669c9966983`).

## Final tree checks

Canonical non-quick `tool/gates.sh` on the final implementation tree passed
with rc 0 and ended `== all gates passed`
(`/home/ubuntu/gates-0186-second.log`, SHA-256
`99bde5a17f22e877f31e17c90a8698d8a7c47328d0e57e728cf9f797b424aeb8`). The run
included Rust formatting/clippy/tests/product features/dependency security,
WASM/JPEG-XL/local-voice compositions, all app/package format-analysis-tests,
both disposable filesystem harnesses, browser-vault and cross-product browser
matrices, the production-shaped Library browser matrix, generated-file,
documentation and static-contract checks.
