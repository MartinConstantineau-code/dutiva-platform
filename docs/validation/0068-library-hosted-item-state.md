# Validation 0068: Library hosted item state foundation

Date: 2026-12-18. This record covers the local encrypted-store foundation
for hosted item metadata synchronization. It does not implement the network
sync pass.

## Implementation evidence

Store migration 62 adds `shelf_hosted_items`, including dirty/server-removal
state, mirror revision state, and the durable exact-operation fields needed
for a later first network write: operation id, write kind, base revision,
random-nonce ciphertext, record stamp, and committed object manifest id.
Existing `synced` items are marked dirty without sending anything; existing
device-only items are not.

Item mutations now mark hosted state in the same database transaction as the
visible mutation. Moving an item to `synced`, editing it, changing its
position or collection membership, deleting/restoring it, moving it away,
and deleting it for good all have explicit state meaning. Recently deleted
remains an item-record upsert because the record carries `deleted_at`.
Moving away is mode 1 server removal (device copies remain); deleting for
good is mode 2 erase-everywhere. The mode is local exact-retry state and is
later carried inside the encrypted delete record, not as plaintext server
metadata.

The item record shape, build operation, and apply operation moved from
`shelf_own.rs` into shared `shelf_record.rs`. The person-hosted route still
applies records as `own`; the shared operation now accepts the place so the
Dutiva-hosted route can apply records as `synced` without duplicating the
cryptographic/manifest rules.

## Validation

- `cargo check -p dutiva-core --features library` passed after each
  structural step.
- `cargo test -p dutiva-core --features library migration_62 -- --nocapture`
  passed: existing synced rows migrate dirty as upserts (including a row
  already in Recently deleted), and device-only rows do not.
- Focused regression `hosted_item_mutations_mark_sync_state_atomically`
  passed: no device row appears at import; moving to `synced` creates dirty
  state; mutations keep it as an upsert; moving away marks server removal.

`tool/gates.sh` passed in full. Its workspace Rust run passed 1009/1009
tests; six explicit external-input or measurement fixtures remained ignored
and are not counted as passed. The `shelf_jxl` feature composition, which
omits the person-hosted item route, passed Clippy and its tests after the
shared record code was feature-gated correctly.

## Boundaries

This does not push or pull item records, alter the hosted feed behavior, or
resolve conflict/lifecycle policy. No production migration, deployment or
merge occurred.
