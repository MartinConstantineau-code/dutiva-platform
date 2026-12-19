# Validation 0103: owner-only Careers, Press and Sentinel exports

Date: 2026-12-19
Status: defect fixed in source; local regression validation only, no production deployment or merge

## Scope and reproduced defect

Validation 0102 corrected Invest, Wellness and Library's native file writes,
but the same plaintext-export boundary remained in Careers, Press and
Sentinel. Their native save path used `XFile.saveTo`; on Linux its in-memory
byte path writes through Dart `File.writeAsBytes`, which has no creation mode.
A direct probe of that exact API under the machine's normal `022` umask
reproduced a world-readable member export:

```text
/tmp/xfile-export-mode-probe.json:100644
```

The leading `100644` is a regular file with owner/group/other permissions
`0644`. Careers exports candidate/profile/application data, Press exports
organization desk records, and Sentinel exports estate/security data. These
copies are plaintext member data and must not be readable by another account
on a shared desktop filesystem. Careers and Press also had no visible failure
for a non-core save error, and Sentinel's save path had neither injection for
a regression test nor a visible save failure.

## Root cause and correction

The three apps now use the shared `dutiva_files` owner-only boundary for
native saves: POSIX creation of a sibling temporary file at `0600`, verified
permission repair before bytes are written, atomic rename over the chosen
copy on POSIX, and fail-closed behaviour on filesystems that cannot enforce
the mode. Browser saves keep the existing in-memory `XFile` download path;
the no-file browser stub is never invoked there.

Sentinel export saving is now injectable like Careers and Press. All three
apps show their existing bilingual generic failure when owner-only saving or
another non-core save error fails, rather than throwing it away silently or
leaving an unhandled error.

## Regression evidence

- Real native save-path regressions passed in each app
  (`/tmp/careers-export-test-0103.log`,
  `/tmp/press-export-test-0103.log`,
  `/tmp/sentinel-export-test-0103.log`): exact JSON bytes, final mode `0600`,
  and replacement of a deliberately loosened `0644` file back to exact bytes
  and `0600`.
- Widget regressions passed in each app
  (`/tmp/careers-export-widget-0103.log`,
  `/tmp/press-export-widget-0103.log`,
  `/tmp/sentinel-export-widget-0103.log`): an owner-only save failure is
  visible, the misleading success message is absent, and no test exception
  escapes.
- Mutation sensitivity: routing Press's native save back to `XFile.saveTo`
  made its real save-path regression fail with actual mode decimal `420`
  (`0644`) versus expected `384` (`0600`); the source was restored
  byte-identically (`restored_cmp:0`) and the regression passed again
  (`/tmp/export-routing-mutation-0103.log`).
- `flutter analyze` is clean for Careers, Press and Sentinel.
- Press's WASM web build completed successfully
  (`/tmp/press-web-build-0103.log`), proving the browser compilation accepts
  the conditional native/stub file boundary while retaining the in-memory
  browser branch.
- Full-tree `tool/gates.sh` passed on the implementation tree
  (`/tmp/gates-0103.log`), including all app/package tests and real-Chrome
  browser speech validation. After this evidence note's final bookkeeping,
  `dart run tool/check_docs.dart` and `git diff --check` passed on the final
  tree.

## Boundaries

This is Linux local evidence. macOS uses the same POSIX implementation in
source but was not executed here; Windows, iOS and Android rely on their
sandbox/profile ACL boundaries and were not physically exercised. Browser
download behaviour, share-sheet recipient behaviour, filesystem coverage
beyond the validation in 0102, screenshots/backups and physical-device
custody remain outside this evidence. No production data, service,
deployment or merge was used.
