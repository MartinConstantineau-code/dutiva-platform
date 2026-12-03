# Devin: Library's `shelf@2`, compression and deduplication

Paste after `shared-rules.md`. Runs after [app-library.md](app-library.md)
step 1 (the playback spike) has passed.

---

## Task

Build ADR-0029's steps 2 to 4 in the core: the `shelf@2` format
(content-defined chunks, keyed chunk ids, deduplication inside one
library, zstd per chunk, sealed manifests, the rebuild check), then
JPEG XL for JPEG photos (byte for byte) and PNG (same pixels, opt-in),
then recompaction. Pure functions and the `shelf` domain only; nothing
touches a server in this session.

## Repository

`martin.constantineau/dutiva-platform` (write): `core/dutiva-core`
(`shelf_crypt.rs`, a new `shelf_pack.rs`, the `shelf` domain), the
bindings, `tool/shelf_bench.py`.

## Read first

ADR-0029 in full (accepted 2026-11-24), ADR-0028 decisions 2, 3, 6, 10
and 14, `docs/specs/shelf-format.md` (the format, byte by byte),
`core/dutiva-core/src/shelf_crypt.rs` and its tests,
`docs/wiki/Core.md`, `docs/wiki/Testing.md`.

## Where it stands

- `shelf@1` is built (`shelf_crypt.rs`, feature `shelf`, 10 tests, not
  yet in the default features).
- Step 1 of ADR-0029 is done: the measurements are in the ADR. Founder's
  answers: the 10% bar is read over the whole library counting PNG to
  JPEG XL (10.7% on the public set: passes); PNG to JPEG XL is opt-in;
  no patent search; self-hosting allowed.

## Work, one merge request each

1. **`shelf@2` in the core** (`shelf_pack.rs`, feature `shelf`):
   streaming packer over `std::io::Read` with a `has(id)` callback and a
   sink for new sealed chunks; the manifest and its sealing; opening a
   chunk with the id check; locating an offset; rebuilding with the hash
   check. Crates, latest stable, pure Rust where one exists so phones
   and WebAssembly build alike: `fastcdc` (v2020 `StreamCDC`), `blake3`
   (its `pure` feature on `wasm32`), and zstd: measure `ruzstd`'s
   encoder against the `zstd` crate on `tool/shelf_bench.py`'s public
   set and on a WebAssembly build, and pick with the numbers in the MR.
   Every test the spec lists. Clippy pedantic clean.
2. **Into the `shelf` domain:** items written as `shelf@2`, `shelf@1`
   still read; chunk references and the sweep's rule (never sweep
   without every manifest); "12.4 GB of files, using 9.1 GB" from the
   core. Both bindings regenerated.
3. **JPEG XL** (ADR-0029, decision 4): libjxl behind a feature
   (`shelf_jxl`) for Android, iOS, Linux and WebAssembly, or a platform
   decoder where one exists; `jpeg_jxl` kept only when the bytes come
   back exactly, `png_jxl_pixels` only when the pixels do and only when
   the person has opted in. Measure library size added per platform and
   import time per photo on a modest Android emulator profile; write
   both in the ADR. If libjxl can't build for WebAssembly, the browser
   imports without the transform and the phone recompacts later.
4. **Recompaction** (step 4): the rules in the spec; the core decides,
   the app only reports charging, Wi-Fi and idle.
5. **Wiki:** the Core page's `shelf` section, Roadmap, Home.

## Rules that bite here

- Nothing is ever lost: no original is let go before the rebuild check
  passes. A failure keeps the original as stored and logs nothing about
  its content.
- No lossy transform of any kind.
- No claim of a saving anywhere in the app or the site without the
  benchmark behind it (ADR-0029, decision 9).
- Keys never leave the core; nothing logs a key, an id with a name, or
  a file's content.

## Done

Pre-commit gate passes with `--features shelf` (and `shelf_jxl` where
built); `cargo test -p dutiva-core --features shelf --release --
--ignored` runs the 1 GiB stream; the JPEG XL numbers are in the ADR.
