# Validation 0102: owner-only member files on native desktops

Date: 2026-12-19
Status: defect fixed in source; local regression validation only, no production deployment or merge

## Scope and reproduced defect

Issue #2's vault/confidentiality work and Library's ciphertext-at-rest rules do
not permit plaintext exports, viewer copies or sealed Library chunks to become
readable by another account on a shared desktop filesystem. A direct Dart probe
under the machine's normal `022` umask reproduced the defect before the fix:

```text
/tmp/.../export.json:100644
/tmp/.../chunk.part:100644
```

The leading `100644` is a regular file with owner/group/other permissions
`0644`. Both Invest and Wellness wrote plaintext JSON exports that way. Library
wrote sealed `.part` chunks that way, wrote viewer plaintext under a `0700`
directory but without a file owner-only boundary, and wrote user-selected
plaintext save copies plainly. Existing loose Library chunks were not migrated.

## Root cause and correction

Dart's `File.writeAs*`/`openWrite` creation APIs do not accept a POSIX creation
mode, so files inherited the process umask. Merely calling `chmod` after a
world-readable creation would also leave a local race: another account could
open the empty file before the mode changed and keep that descriptor while
sensitive bytes were written.

The new shared `dutiva_files` package now owns the native file boundary:

1. on Linux/macOS it uses POSIX `open` through FFI with
   `O_WRONLY|O_CREAT|O_EXCL` and mode `0600` for a unique sibling temporary
   file, before any sensitive byte exists;
2. it verifies/repairs the mode before writing, writes through that owner-only
   temporary file, then atomically renames it to the final name on POSIX;
3. after every POSIX `chmod` it re-stat()s the path, so filesystems such as
   vfat that silently cannot hold POSIX ownership modes fail closed;
4. owner-only directories are created through POSIX `mkdir` at `0700`; a
   final-component link or non-directory fails closed rather than redirecting
   plaintext;
5. mobile sandbox/Windows ACL behaviour is unchanged, while browser callers
   continue using memory/OPFS and never reach the native file implementation.

Invest and Wellness export copies now use this boundary. Invest also surfaces a
bilingual save/share failure rather than throwing it away silently. Library's
sealed-file directory is owner-only, pre-existing loose sealed files are
tightened before use, new sealed chunks use owner-only temporary files, and
viewer/save plaintext copies use the same streaming implementation.

## Regression evidence

- `dutiva_files` tests passed 6/6
  (`/tmp/dutiva-files-tests-0102.log`): exact string/byte/stream contents,
  final `0600` modes, atomic temporary cleanup, replacement staying `0600`,
  no-overwrite failure preserving existing bytes, owner-only directory
  creation, final-link refusal, and loose file/directory migration.
- Mutation sensitivity: replacing POSIX owner-only creation plus pre-write
  verification with plain Dart creation made the three write regressions fail
  with actual mode decimal `420` (`0644`) versus expected `384` (`0600`); the
  source was restored immediately and all 6/6 tests passed again
  (`/tmp/owner-mode-mutation.log`).
- `strace` of the real probe showed the sensitive temporary file created as
  `openat(..., O_WRONLY|O_CREAT|O_EXCL, 0600)` before the later write open and
  then published by `renameat`; no world-readable sensitive-write window was
  present (`/tmp/owner-strace.log`).
- Disposable loop-device validation passed 2/2
  (`/tmp/owner-filesystem-0102.log`): ext4 wrote exact `secret` bytes as
  `0600`; vfat returned `OwnerOnlyFileFailure`, with neither the target nor a
  partial temporary file left behind.
- Library's real IO implementation passed 2/2
  (`/tmp/library-files-tests-0102.log`): a pre-existing loose `0755` sealed
  store directory and `0644` chunk were tightened to `0700`/`0600`, a new
  sealed chunk was exact and `0600`, and a plaintext viewer copy was exact,
  `0600`, in a `0700` cache and removed on close.
- Wellness's real Linux export path passed 1/1
  (`/tmp/wellness-export-test-0102.log`): the downloaded JSON was exact and
  `0600`; after the file was deliberately loosened to `0644`, replacement was
  exact and `0600` again.
- Invest export widget regression passed 4/4
  (`/tmp/invest-export-tests-0102.log`), including the bilingual visible
  failure when owner-only saving fails.
- `flutter analyze` is clean for `dutiva_files`, Library, Invest and Wellness.
- Invest's WASM web build completed successfully, proving the browser bundle
  selects the no-file stub rather than the native FFI implementation
  (`/tmp/invest-web-build-0102.log`).
- Full-tree `tool/gates.sh` passed on the implementation tree
  (`/tmp/gates-0102-final.log`). After this evidence note's final bookkeeping,
  `dart run tool/check_docs.dart` and `git diff --check` passed on the final
  tree.

## Boundaries

This is Linux local and disposable-loop-device evidence. macOS uses the same
POSIX boundary in source but was not executed here; Windows, iOS and Android
rely on their sandbox/profile ACL boundaries and were not physically exercised.
The vfat drill proves fail-closed behaviour on one non-POSIX-permission
filesystem, not compatibility with every filesystem. Browser OPFS/IndexedDB,
platform backup/screenshot behaviour, share-sheet recipient behaviour, and
physical-device custody remain outside this evidence. No production data,
service, deployment or merge was used.
