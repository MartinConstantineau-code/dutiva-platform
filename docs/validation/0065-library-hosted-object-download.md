# Validation 0065: Library hosted object download

Date: 2026-12-18. This record covers the first hosted object-download client
primitive. It is a required building block for cache repair and multi-device
item sync, not full item synchronization or automatic repair.

## Implemented correction

`library_hosted_download` now signs a chunk read only after the core proves
that the keyed chunk belongs to the requested local `synced` `shelf@2` item.
The presigned URL is confined to HTTPS or reviewed loopback/private validation
HTTP; the object response is bounded to the maximum sealed chunk,
must match the signed byte length exactly, and must open to the keyed chunk id
before bytes are returned.

The app remains the byte carrier. Its `hostedChunkDownload` writes only the
core-returned ciphertext under the core-named file, reads back what was
actually stored, and calls `library_hosted_downloaded`. The core proves those
stored bytes again before updating the local generation length used by later
upload declarations. This two-step boundary preserves the core/app file split
without pretending the core can see app files.

Both binding surfaces expose the new public core methods in the same change;
generated Dart, Kotlin and Swift bindings were regenerated.

## Evidence

Commands run locally on 2026-12-18:

- `cargo test -p dutiva-core --features library hosted_object_download -- --nocapture`:
  2/2 passed, covering authenticated ciphertext round-trip and refusal of a
  substituted object.
- `cargo test -p dutiva-core --features library hosted_downloaded_generation -- --nocapture`:
  passed, proving a valid smaller recompacted generation downloads and its
  confirmed length replaces the local generation length.
- `cargo clippy -p dutiva-core --features library --all-targets -- -D warnings`: passed.
- `cargo test -p dutiva-core --features library`: 185/185 passed; five
  explicit external-input/live/measurement fixtures ignored and not counted.
- `python3 backends/library/supabase/tests/library_hosted_object_client.py`:
  passed. The real core uploaded through disposable Supabase edge functions
  and the pinned object server, then downloaded the first chunk through a
  signed object URL and byte-compared/authenticated it.
- `flutter analyze` in `apps/library`: no issues.
- `flutter test test/app_test.dart --plain-name 'hosted chunk download writes then confirms the bytes actually stored'`:
  passed.
- `dart run tool/check_docs.dart`: clean.

Full `tool/gates.sh` passed after these changes, including workspace Rust
1007/1007 tests passed, six explicit external-input/measurement fixtures
ignored/not counted, native/wasm composition, JPEG XL/local-voice composition,
Flutter apps, real-Chrome browser speech, documentation, migration/static/generated
checks and CI contract checks. `cargo deny` remained the standing optional
unavailable-tool skip.

## Boundaries

This does not implement hosted item metadata sync, automatic missing-file
repair, object deletion orchestration, hosted recompaction orchestration or a
second-device end-to-end item flow. Browser object download depends on the
future bucket's authorized CORS configuration. No production resource exists
and no deployment or production migration occurred.
