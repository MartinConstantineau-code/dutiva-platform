# Validation 0212: Invest Tally transcript pagination

## Defect and reproducible failure

Before the correction, rereading one Tally conversation fetched its ascending
messages in one `PostgREST` response and then replaced that conversation's
messages on the device. One response can be capped independently of the
client's requested limit, so a capped response silently dropped server-held
messages from the device's replacement cache.

The pre-fix disposable PostgreSQL/PostgREST probe staged one synthetic
conversation with 1,001 messages. The direct ascending first response held
exactly 1,000 rows and omitted the target message. A real public Invest core
then reread the thread through the public `tally_send` path and reported:

```text
"message_rows": 1000
"target_present": false
RuntimeError: capped Tally transcript reads omitted server-held rows
rc:1
```

Pre-fix log: `/home/ubuntu/invest-thread-prefix.log`, SHA-256
`f0b5b72747cdfa137a829dd000f0d50e08bfa3c63fc49a5866ea5f9eed7e2fd0`.

## Root cause

The thread reread confused one successful response with a complete transcript.
There was no deterministic tie-break or continuation cursor, and no empty-page
proof of completion before `DELETE FROM tally_messages WHERE thread_id = ?`
replaced the local transcript.

## Correction

`fetch_thread` now reads the conversation's messages through complete ascending
`(created_at, id)` keyset pages. Only an empty page ends the read; malformed or
duplicated rows fail closed before the replacement cache is written. The
thread-list and bulk synchronized message collections remain explicitly bounded
recent-history reads; this correction covers the authoritative one-thread
reread.

No public product facade API changed; binding regeneration was not required.

## Evidence

Focused standalone disposable PostgreSQL/PostgREST fixed log:
`/home/ubuntu/invest-thread-live.log`, SHA-256
`bcc52f593202f9ceda97643c2aa0eb2cdf75fe6f21d575d18e4f1e674b0df0d2`, `rc:0`.
Exact passing evidence:

```text
"direct_rows": 1000, "direct_target_present": false
"message_rows": 1001
"target_present": true
```

Focused Rust regression: `/home/ubuntu/invest-thread-rust-focused.log`,
SHA-256 `7ad08f72a245e993e4900fc96ad3061c33cd6c0f2fd832f7c196238ac97f00a4`,
1/1, `rc:0`. The regression uses equal `created_at` values so the `id`
tie-break is required, not merely present in the request.

Mutation evidence: `/home/ubuntu/invest-thread-mutations.log`, SHA-256
`69a9414f138cd8b39f7e9d7d568e8121200a499d06901ccf5c5c8726fc0f7d9c`, `rc:0`.
All three targeted wiring mutations were detected: a single response,
first-keyset-page-only continuation and removal of the `id` tie-break. The
byte-identical restored controls passed, including the final-tree live control
`message_rows: 1001`, `target_present: true`. One earlier mutation fixture hit
the wrong helper for the first-keyset mutation and is preserved as
`/home/ubuntu/invest-thread-mutations-invalid-fixture.log`, SHA-256
`91a66bd2de39a7bb07c9070600cc07e001b0f69f6ceaf94b355573c4e483afb5`; it was
invalid harness evidence, not product evidence.

Static contracts: `/tmp/thread-static.log`, SHA-256
`ba895f27645aac1fd64f250c5a4d061897189477bc24fc58675b1dcaa6c8de7f`, 56/56,
`rc:0`.

Strict Rust evidence: `/home/ubuntu/invest-thread-rust-strict.log`, SHA-256
`80554c57043bd104ef9d3185d389150fb786c690373f5a146c866f7cefceccdf`, `rc:0`:
rustfmt check, strict all-products clippy and 1,198 passed/10 ignored tests.

Repository-owned disposable PostgreSQL/PostgREST integration:
`/home/ubuntu/invest-thread-integrated-live.log`, SHA-256
`aa58ceba78d8c27179051e4fe82bd47bc216078aab9414d0baa92781631a00cb`, `rc:0`. Exact passing evidence repeats the direct
1,000-row cap without the target and the real public-core result
`message_rows: 1001`, `target_present: true`. The same harness reran all
pre-existing synchronization, positions/trades/check-up pagination,
market-price chunking and internal-tier export proofs.

Canonical full gates: `/home/ubuntu/gates-0212.log`, SHA-256
`369fdc26b2374359757cdade380e7da4e29d267a1abf2b383ba50f86e58e718d`, `rc:0`,
ending `== all gates passed`. The first gates attempt is preserved as invalid
infrastructure evidence because VM disk exhaustion stopped the browser matrix
before product assertions; the same unmodified gates were rerun after disposable
Docker artifacts were reclaimed.

Remaining evidence to record before closure: controlled pipeline and issue
evidence.

## Boundary

This validation covers `fetch_thread`, the authoritative reread of one Tally
conversation. It does not change or claim complete history for the intentionally
bounded Tally conversation-list sync, bulk recent-message sync or pending
review inbox. The fixture's `chat` edge response only returns the pre-staged
thread id so the public core performs its real reread; it is not production
edge-function evidence. This is synthetic disposable PostgreSQL/PostgREST
evidence, not hosted Supabase, production deployment or member-data evidence.
