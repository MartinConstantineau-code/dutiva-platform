# bindings/uniffi

The UniFFI adapter that exposes `dutiva-core` to native Swift and Kotlin
clients (watchOS, Wear OS, visionOS, Android XR).

- `src/`: the adapter crate `dutiva-uniffi` (UniFFI 0.32 proc-macros).
  Every product has its owned object, and the crate has one Cargo feature per
  product so a native client can compile only its own core (ADR-0031). The
  committed Kotlin/Swift bindings are the all-products check surface; product
  clients use their product feature when building the native library.
  Library's shelf/own records, Wellness's and HR's extracted exact-shape
  records, Careers', Press', Sentinel's, Ops' and Invest's exact-shape facade records, the shared assistant-autonomy records and the
  local/own-assistant records come from `dutiva-types` through UniFFI
  remote mirrors.
- `kotlin/`, `swift/`: the generated all-products check bindings, committed.
  Do not edit by hand. `kotlin-invest/` is Invest Wear's generated
  product-only binding.
- `swift-check/`: the Swift bindings run under Swift Testing (Linux or
  macOS), via `run.sh`.
- `bindgen/`: the host-only generator binary.

Regenerate after changing `src/`, and keep the Flutter adapter in step,
in the same commit. Commands and the type mapping are in the wiki:
[Bindings](../../docs/wiki/Bindings.md).
