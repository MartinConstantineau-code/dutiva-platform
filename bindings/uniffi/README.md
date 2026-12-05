# bindings/uniffi

The UniFFI adapter that exposes `dutiva-core` to native Swift and Kotlin
clients (watchOS, Wear OS, visionOS, Android XR).

- `src/`: the adapter crate `dutiva-uniffi` (UniFFI 0.32 proc-macros).
  It keeps the monolithic native surface transitionally while ADR-0031 moves
  implementation ownership off `Core`; every product also has its owned object.
  Library's shelf/own records, Wellness's and HR's extracted exact-shape
  records, Careers', Press', Sentinel's, Ops' and Invest's exact-shape facade records, the shared assistant-autonomy records and the
  local/own-assistant records come from `dutiva-types` through UniFFI
  remote mirrors.
- `kotlin/`, `swift/`: the generated bindings, committed. Do not edit by
  hand.
- `swift-check/`: the Swift bindings run under Swift Testing (Linux or
  macOS), via `run.sh`.
- `bindgen/`: the host-only generator binary.

Regenerate after changing `src/`, and keep the Flutter adapter in step,
in the same commit. Commands and the type mapping are in the wiki:
[Bindings](../../docs/wiki/Bindings.md).
