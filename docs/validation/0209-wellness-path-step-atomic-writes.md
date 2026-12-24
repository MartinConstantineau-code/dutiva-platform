# Validation 0209: Wellness path-step atomic writes

## Defect and reproducible failure

Before the correction, the public Wellness core read a path enrolment, computed
the complete replacement `done_positions` array on the device, and wrote that
array back with one direct row update. Two devices checking different steps at
the same time could therefore overwrite one another even when both writes
succeeded.

The deterministic disposable PostgreSQL/PostgREST fixture held the enrolment row
locked until both real public-core writes had arrived and were blocked, then
released it. Both pre-fix devices reported success, yet only one transition
survived:

```text
"blocked_before_release": true
"results": [{"position": 1, "write_ok": true}, {"position": 2, "write_ok": true}]
"state": "2|active"
RuntimeError: concurrent path-step writes lost one server transition
rc:1
```

Pre-fix log: `/home/ubuntu/path-step-atomic-prefix.log`, SHA-256
`e589c1c22601b6699d9d16e5c569970be543030220ae58914e940686f1465a2e`.
(The surviving position is scheduling-dependent; the required defect evidence is
that exactly one of positions 1 and 2 survives.)

## Root cause

The atomic transition boundary was wrong: current server progress, the new step
state, the deduplicated ordered progress array, completion and `finished_at`
were not decided in one server-side row-locking transaction. A row PATCH cannot
merge two device-computed replacement arrays.

## Correction

`portal_path_step_write` is a server-side authenticated RPC. It validates the
member, active enrolment and path step, locks the enrolment row, merges the
single requested transition into current server progress, writes the ordered
deduplicated array, derives completion, and finishes the path atomically. The
public Wellness core now calls that transition instead of writing the enrolment
row directly.

No public product facade API changed; binding regeneration was not required.

## Evidence

Fixed focused disposable PostgreSQL/PostgREST log:
`/home/ubuntu/path-step-atomic-live.log`, SHA-256
`96e8f457a65ba0fa96c549e3cf5b18110b543d2dedb482536bf03d6063cbd985`, `rc:0`.
Exact passing evidence:

```text
"blocked_before_release": true
"results": [{"position": 1, "write_ok": true}, {"position": 2, "write_ok": true}]
"state": "1,2|active"
"uncheck_status": 200
"unchecked_state": "1|active"
"recheck_status": 200
"bad_step_status": 400
"bad_step_message": "invalid_practice"
"finish_results": [200, 200]
"finish_state": "1,2,3,4|finished|dated"
```

Focused mutation log: `/home/ubuntu/path-step-atomic-mutations.log`, SHA-256
`1bc1cab94879feec98cce5480058f2a35717c9488d5f429bc53a1bbb42969f7c`, `rc:0`.
All five targeted mutations were detected: device-computed array replacement,
missing server row lock, accepting an invalid step, failing to remove an
unchecked step, and never writing completion. The byte-identical restored control
passed.

Static contracts: `/home/ubuntu/path-step-static-main.log`, SHA-256
`11208c53e2a1b4f2d21a74e71f590ae968d1de9418e195c65de7c5aacd5ed5d1`, 53/53,
`rc:0`.

Migration contracts: `/home/ubuntu/path-step-migration-main.log`, SHA-256
`06ade0ed801f53049355be9545c314ac5ae2a024ceb3804f6a9aea2ca9b45de7`, including
the Wellness transaction runner and SQL-aware scanner, `rc:0`.

Documentation validation: `/home/ubuntu/path-step-docs-main.log`, SHA-256
`fd6d01e5aa0dcc689e7e856d09b0f03dc8f012ad420b0891b41159b0e033fd04`,
374 Markdown files clean, `rc:0`.

Repository-owned disposable PostgreSQL/PostgREST integration:
`/home/ubuntu/path-step-member-live.log`, SHA-256
`1cf77795b759dee591fc14cb6a8763296b41f80f72511f7bf968657e0531cdc2`, `rc:0`.
Its exact path-step proof reports `done_positions: [1, 2, 3, 4]`,
`finish_dated: true`, `invalid_step_refused: true`, `status: "finished"` and
`uncheck_rechecked: true`, while the complete member-row harness also passed
all pre-existing synchronization and conflict-regression proofs.

Focused Rust regression: `/home/ubuntu/path-step-rust-focused-main.log`, SHA-256
`921bdf601498853870151313277604677dba4d8a1037735a4b5a6ec0aa47b1f7`, 1/1,
`rc:0`.

Strict Rust: `/home/ubuntu/path-step-rust-strict.log`, SHA-256
`91362f01bb647a4ebb4457a6d1466e5dc2f8a49998781640387787b7b288635f`; rustfmt,
strict all-products clippy and 1,195 tests passed with 10 pre-existing ignored
tests unchanged, `rc:0`. The first strict attempt exposed one clippy integration
defect in the new fake binding implementation (`map(_).unwrap_or_default()`);
it was corrected and the full strict evidence above is from the corrected tree.

Canonical full gates: `/home/ubuntu/gates-0209.log`, SHA-256
`046399d63ded49fddffb6214adfdcbe1010465ac4efbdb529ca88a0e2456eafe`,
`== all gates passed`, `rc:0`.

Remaining evidence to record before closure: controlled pipeline and issue
evidence.

## Boundary

This validation covers the atomicity of `set_path_step`. It does not decide the
rollout cutoff for older clients that still patch enrolment rows directly, nor
does it redesign the separate start/leave-path lifecycle.
