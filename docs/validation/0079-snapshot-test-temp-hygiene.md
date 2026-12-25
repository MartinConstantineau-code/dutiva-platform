# Validation 0079: Snapshot test temporary-file hygiene

Date: 2026-12-18. This record covers the test-environment defect found while
validating the dependency-security gate. It changes test cleanup only; no
product rule or test coverage changed.

## Reproduced failure

`tool/gates.sh` repeatedly stopped progressing in `apps/invest`'s ordinary
`flutter test` run. After retrying and collecting a more explicit failure,
Flutter reported that it could not copy a test compilation artifact because
the target device was full (`ENOSPC`). The root filesystem had only tens of
megabytes free.

The first working theory, high-fanout Flutter compilation, was disproved:
after disk space was recovered, the unchanged ordinary `flutter test` fanout
in `apps/invest` passed all 180 tests in about 53 seconds. No concurrency
restriction was kept.

## Root cause

Snapshot unit tests created a unique directory under `/tmp` for every vault
and never removed it. Before cleanup there were 1,574 directories named
`dutiva-snapshot-concurrent-*`; most were about 5.5 MiB each, accounting for
roughly 8.6 GiB. Hundreds of additional snapshot-test directories accounted
for about another 579 MiB.

A focused pre-correction reproduction confirmed the leak directly:

```text
before=731 after=744 rc=0
test result: ok. 1 passed
```

The passing `snapshots_keep_transaction_invariants_while_writes_continue`
test added 13 persistent directories in one run. Repeated full-gates runs
therefore eventually exhausted the disk and made unrelated Flutter tests fail
or stall.

## Implemented correction

`core/dutiva-core/src/snapshot.rs` tests now use a small `TestDir` guard whose
`Drop` implementation removes the unique temporary directory. Because Rust
drops later variables first, open stores close before their directory is
removed; the guard also runs during test unwinding.

## Regression evidence

Commands run locally on 2026-12-18:

- After deleting the old leaked directories, the count was zero.
- Post-correction `cargo test -p dutiva-core snapshot::tests --quiet`:
  6/6 passed.
- After that complete snapshot test module run, the count of
  `/tmp/dutiva-snapshot-*` directories remained zero.
- Post-cleanup ordinary `flutter test` in `apps/invest`: 180/180 passed.
- Full `tool/gates.sh`: passed on the final tree, ending with
  `== all gates passed`. After that full run the count of
  `/tmp/dutiva-snapshot-*` directories was still zero.

No test was removed, skipped, weakened or counted as passed because of this
cleanup change.

## Boundaries

- This does not prove no other test ever leaves temporary files; it closes
  the reproduced disk-exhaustion source.
- The product snapshot implementation is unchanged.
- No production deployment or merge exists.
