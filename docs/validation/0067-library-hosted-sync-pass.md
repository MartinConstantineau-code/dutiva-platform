# Validation 0067: Library hosted sync pass

Date: 2026-12-18. This record covers the Library app's serialized hosted
sync byte-carrier pass. It composes already validated collection metadata
sync and object upload; it does not implement hosted item metadata sync or
activate hosted sign-in.

## Implementation evidence

`CorePort` now exposes the bridge's `librarySyncCollections` method.
`Workspace.hostedSync` holds the same hosted turn across the core's
collection metadata sync and the app's object byte transfer. Object upload
was factored into `_hostedObjectSyncOnce` so the combined pass does not
release and reacquire the hosted turn between metadata and bytes.
`hostedObjectSync` remains the standalone object-only entry point with the
same serialization.

## Validation

- Focused regression `one hosted pass orders collection metadata before
  object transfer` passed: invocation order was collection sync, upload-job
  preparation, chunk byte transfer, then manifest commit.
- `flutter analyze` in `apps/library` passed.

Full `tool/gates.sh` passed after these changes, including workspace Rust 1007/1007 tests passed, six explicit external-input/measurement fixtures ignored/not counted, native/wasm composition, JPEG XL/local-voice composition, Flutter apps, real-Chrome browser speech, documentation, migration/static/generated checks and CI contract checks. `cargo deny` remained the standing optional unavailable-tool skip.

## Boundaries

No production project exists and hosted sign-in remains inactive in shipped
builds. This does not implement hosted item metadata sync, deletion
orchestration, recompaction orchestration, deployment, or merge.
