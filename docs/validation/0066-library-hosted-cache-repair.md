# Validation 0066: Library hosted cache repair

Date: 2026-12-18. This record covers the Library app's first use of the
hosted object-download primitive from validation 0065: repairing a missing
or damaged hosted sealed chunk before opening, and bringing every hosted
piece home before changing an item back to device storage. It is not hosted
item metadata synchronization.

## Implementation evidence

`Workspace` now treats a read/open failure for a `synced` item as a
cache-repair case rather than terminal data loss. It downloads the named
sealed chunk through the core's authenticated hosted path, writes it,
confirms the bytes actually read back, then opens the stored ciphertext.
Ordinary `device` failures still fail closed; `own` keeps its existing
person-hosted fetch path.

Moving any remote item back to `device` first downloads every missing or
unreadable piece. For a hosted item, each piece is written and confirmed
through `hostedChunkDownload`; only after every piece is present does the
workspace ask the core to change place. This is the byte-carrier boundary:
the app still never sees plaintext, object credentials or signing rules.

## Validation

- Focused regression `a missing hosted sealed chunk is repaired before the
  item opens` passed: the local sealed file was removed from a `synced`
  item, the hosted ciphertext was downloaded and confirmed, and the item
  opened byte-exactly.
- Focused regression `taking a hosted item back downloads every missing
  piece before the place changes` passed on a multi-chunk item: every
  missing piece was downloaded/confirmed before `setPlace` completed as
  `device`.
- `flutter analyze` in `apps/library` passed.
- The complete `apps/library` Flutter suite passed.

Full `tool/gates.sh` passed after these changes, including workspace Rust
1007/1007 tests passed, six explicit external-input/measurement fixtures
ignored/not counted, native/wasm composition, JPEG XL/local-voice composition,
Flutter apps, real-Chrome browser speech, documentation, migration/static/generated
checks and CI contract checks. `cargo deny` remained the standing optional
unavailable-tool skip.

## Boundaries

This does not implement hosted item metadata sync, expose a hosted-sync UI,
perform object deletion orchestration, or define the product lifecycle for
moving away from `synced` after server admission. Those remain separate
engineering prerequisites. No production deployment or migration occurred.
