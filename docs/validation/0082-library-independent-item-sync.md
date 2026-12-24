# Validation 0082: Library independent hosted item sync

Date: 2026-12-18. This record covers one metadata-sync ordering defect found
while implementing Library's remaining network scheduling rules. It does not
claim production deployment or physical-device evidence.

## Reproduced defect

The regression `hosted_item_waiting_objects_does_not_block_an_independent_item`
creates two synced items. The first still lacks committed object bytes; the
second has every chunk uploaded and committed. Before the correction, metadata
sync returned `upload_incomplete` after zero item writes: the first waiting
item was selected repeatedly and stranded the independent complete item behind
it.

## Root cause

`library_sync_metadata` treated `PushStep::WaitingObjects` as an immediate
pass-level failure. Since dirty item selection is deterministic and starts
with the oldest local mutation, one item waiting for object bytes permanently
hid every later dirty item in that pass even though their records were ready.

## Implemented correction

A metadata pass now carries an in-memory set of item ids found waiting for
objects. Each waiting item is skipped only for the rest of that serialized
pass, so later independent items can prepare and push their exact operations.
The pass still finishes as `upload_incomplete` whenever any item remains
waiting; unrelated writes already applied are durable. Object cleanup for
clean admitted rows still runs before that honest incomplete answer.

No binding surface changed: this is internal core scheduling behavior.

## Regression evidence

- Pre-fix focused regression failed with zero item writes where one was
  required.
- Post-fix `cargo test -p dutiva-core --features library
  hosted_item_waiting_objects_does_not_block_an_independent_item`: passed.
  The first item remains dirty and unsent; the independent item is written
  once and becomes clean.
- Post-fix `cargo test -p dutiva-core --features library hosted_item`:
  passed, 19/19.

- `cargo clippy -p dutiva-core --no-default-features --features library
  --all-targets -- -D warnings`: passed.
- `bash tool/backend_checks_local.sh library-supabase` with the reviewed
  disposable Supabase/object-server toolchain: passed (`SUPABASE_RC=0`),
  including the real-core hosted object client drill. The first invocation
  hit a stale validation process already bound to port 43190; that disposable
  process was stopped and the unmodified drill then passed. The environmental
  failure is not counted as product evidence.
- Final `tool/gates.sh`: passed end to end (`GATES_RC=0`), including Rust
  formatting/Clippy/tests (1065 passed, 6 explicitly ignored optional-input
  tests not counted), product-feature composition, cargo-deny, WASM Clippy,
  shelf_jxl/local-voice validation, documentation/static/generated contract
  checks, every Flutter member's format/analyze/tests, and real-Chrome browser
  speech tests.

## Boundaries

This does not implement the ADR-0028 metered-network large-upload rule. It is
the prerequisite sync independence that rule requires, because a deferred
large upload must not block unrelated small items. No production Supabase
project, object bucket, deployment or merge is claimed.
