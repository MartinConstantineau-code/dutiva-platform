# Devin: Dutiva Library, the spike and the testing build

Paste after `shared-rules.md`.

---

## Task

Carry Dutiva Library through ADR-0028's build order steps 1 to 3: the
playback spike, the core's `shelf` domain, and `apps/library` as a
testing build with this-device-only items. Nothing touches a server in
this session. Step 1 is a gate: if playback misses its budget, stop and
report, because the ADR comes back before anything else is built.

## Repository

`martin.constantineau/dutiva-platform` (write): `core/dutiva-core`
(`shelf_crypt.rs` and the new `shelf` domain behind Cargo feature
`shelf`), the bindings, a new `apps/library`, `tool/shelf_bench.py`.

## Read first

ADR-0028 (Library) in full, ADR-0029 (`shelf@2`, accepted 2026-11-24: read
it, but build it in `app-library-shelf2.md`, not here), ADR-0028
decision 14 (self-hosting: the `own` place; not in this session's
testing build), ADR-0008, ADR-0017, ADR-0027, `docs/wiki/Core.md`,
`docs/wiki/Store-and-Encryption.md`, `docs/wiki/Bindings.md`,
`docs/wiki/Testing.md`. Note the naming: "the library" already means a
part of Wellness (`library.rs`); this product's core domain is `shelf`.

## Where it stands

`shelf@1` (chunked encryption, 1 MiB chunks) is started in
`core/dutiva-core/src/shelf_crypt.rs`. Nothing else is built.

## Work, one merge request each

1. **Spike: chunked encryption** finished in the core with tests
   (round trip, a tampered chunk refused, a truncated file refused, a
   wrong key refused, random access to any chunk), then an encrypted MP4
   played with seeking on an Android emulator and in Chrome, decrypted
   chunk by chunk on the device. Measure time to first frame and seek
   latency against the ADR's budget. Write the numbers in the ADR's
   spike section. **Stop here if the budget is missed.**
2. **The core's `shelf` domain** (feature `shelf`, a store migration):
   items, collections, kinds and their rules, the search index,
   Recently deleted, where each item was left off, and sample items for
   `DUTIVA_PREVIEW` only. Both bindings, regenerated. Rust tests.
3. **`apps/library`, testing build**: import, browse, collections,
   search, viewers (PDF, EPUB, image, text) and players (audio, video),
   `device` items only, over a `CorePort` and an in-memory fake;
   widget tests at phone and laptop, EN and FR, light and dark. Seen on
   an emulator and in Chrome.
4. **Wiki**: a `Library-App.md` page, the Core page's `shelf` section,
   and Home's index, so `tool/check_docs.dart` passes.

## Rules that bite here

- End to end: the server will only ever hold ciphertext. No search,
  thumbnail or transcoding off the device.
- No sharing or public links in v1.
- New dependencies (a PDF or EPUB renderer, a player) are the latest
  stable, each with its reason, and heavy ones sit behind a feature.
- Keep downloads and builds lean; ask before anything large.

## Done

Pre-commit gate passes with `--features shelf`; the spike's numbers are
in the ADR; the testing build is seen on an emulator and in Chrome.
