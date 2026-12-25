# Validation 0100: native vault restore filesystem safety

Date: 2026-12-19
Status: defect fixed in source; disposable loop-device validation only, no production deployment or merge

## Scope and reproduced defect

Issue #2 requires durable native snapshot recovery, filesystem compatibility
and interruption/disk-full regression evidence. While building that drill, the
real restore path reproduced a permission defect: with the machine's normal
`022` umask, `snapshot-restore-probe` created a restored vault as mode `0644`
(`-rw-r--r--`). The bytes are encrypted, but the vault is still sensitive
ciphertext and the engineering wiki requires native vault files to be readable
only by the app.

## Root cause and correction

`write_file_once` already wrote a sibling temporary file, fsynced it,
published it through an atomic no-replace hard link and fsynced the parent
directory. Unlike the online-backup temporary file, however, its
`OpenOptions` did not constrain the Unix creation mode.

The restore temporary file is now created with mode `0600` on Unix, so the
hard-linked restored vault inherits owner-only permissions. Unsupported or
failing filesystems still fail closed rather than weakening the no-replace
rule.

## Regression coverage

- Rust snapshot regression: restoring a snapshot now asserts mode `0600` on
  Unix in addition to exact encrypted bytes and wrong-key refusal.
- `tool/vault_snapshot_blockdevice_test.py` uses small disposable loop-mounted
  filesystems and synthetic bytes, never host vaults or member data:
  - ext4 success preserves exact SHA-256 bytes, mode `0600` and no temporary
    file;
  - vfat, which does not support hard links, returns failure with no target
    and no temporary file;
  - a completely full ext4 filesystem returns failure with no target and no
    temporary file;
  - `SIGKILL` during a large restore leaves crash debris but no target, and a
    later exact restore succeeds with exact bytes and mode `0600`;
  - an existing committed local vault remains byte-for-byte unchanged.
- The temporary file left by a killed restore is crash debris, not a partial
  vault: the target never exists before the atomic no-replace publication.

## Evidence

- Pre-fix reproduction: restored synthetic vault mode `0644` under umask
  `022`.
- Post-fix probe: restored synthetic vault mode `600`.
- `cargo test -p dutiva-core snapshot::tests --features careers`: 6/6 passed.
- `cargo clippy -p dutiva-core --example snapshot-restore-probe --features careers -- -D warnings`: passed.
- `PYTHONDONTWRITEBYTECODE=1 python3 tool/vault_snapshot_blockdevice_test.py`:
  5/5 passed.
- Mutation sensitivity: changing only the restore mode back to `0644` made the
  Unix regression fail with left `420` (octal `0644`) versus right `384`
  (octal `0600`); the source was restored immediately and the focused test
  passed again (`/tmp/snapshot-mode-mutation.log`).
- Full-tree `tool/gates.sh` passed after the correction, probe, regression
  harness and wiki update, ending in `== all gates passed`
  (`/tmp/gates-0100.log`).

## Boundaries

The loop-device drill is real Linux filesystem evidence, but it is not a
power-loss drill, physical-device evidence, Windows/macOS/iOS/Android evidence
or proof of every filesystem. vfat failure is deliberate fail-closed behavior:
Dutiva does not weaken atomic no-replace restoration on a filesystem that
cannot provide it. No production data, service, deployment or merge was used.
