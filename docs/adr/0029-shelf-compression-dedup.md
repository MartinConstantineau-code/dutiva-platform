# ADR-0029: shelf@2, a Library that keeps more in the same space

**Status:** Accepted (2026-11-24). The founder accepted the 10% gate including opt-in PNG conversion; JPEG XL stays. Implementation evidence and open platform gates are in [the shelf validation record](../validation/0029-shelf-validation.md).

**Date:** 2026-11-24
**Deciders:** Martin Constantineau (founder)
**Applies to:** `dutiva-core`'s `shelf` domain and its file format
(`shelf_crypt.rs`); Library's import, export and storage billing.
**Builds on:** [ADR-0028](0028-library-native-app.md) (Library:
end-to-end encrypted chunks, no transcoding, storage paid past 5 GB),
[ADR-0005](0005-local-first.md) (the device does the work).
**Amends:** ADR-0028, decision 2 (the chunk format) and decision 10
(what the allowance counts).

## Current reading

The accepted format uses within-library deduplication and authenticated encryption. Bit-for-bit reconstruction is required except the explicitly consented PNG transform, for which pixels and permitted metadata treatment govern; the original byte hash cannot be required to match a fresh PNG. Preserve the privacy disclosure that equality of chunks within one library is observable. No cross-library deduplication, lossy conversion or unsupported performance claims are authorized. The benchmark and native rollout gates are evidence, not a general guarantee.

The dated text below preserves decision history; later accepted amendments govern where they explicitly supersede earlier text.

## Context

- **The founder's direction (2026-11-24):** a proprietary technology in
  the platform that keeps far more per gigabyte than anyone else, if
  that is possible.
- **What is possible.** No method stores arbitrary data in fewer bytes
  than the information in it. Films, music and most photos are already
  compressed close to that by their codecs. Large lossless savings on
  video don't exist. What does exist:
  - documents, text, subtitles, office files and many PDFs compress
    well;
  - existing JPEGs can be repacked as JPEG XL with JPEG reconstruction:
    commonly about a fifth smaller, restored bit for bit;
  - people keep the same file, or the same pages and frames, more than
    once.
- **What end-to-end encryption rules out (ADR-0028, decision 2):**
  - Encrypted bytes don't compress, so compression must come first.
  - Deduplication across people: the large services save the most by
    storing one copy of a file thousands of people uploaded. That needs
    a server that can tell two people's files are the same, which ours
    can't by design. Deduplication inside one person's library is still
    possible.
- **What is ours.** None of these techniques is new alone. What Dutiva
  can own is the engine that combines them on a modest phone, inside an
  end-to-end encrypted, seekable format, and proves each transform loses
  nothing before the original is let go.

## Decision

1. **Compress, then encrypt: `shelf@2`.** The pipeline on import is:
   whole-file transform (decision 4), then content-defined chunks
   (decision 2), then deduplication (decision 3), then compression per
   chunk (decision 5), then sealing (`shelf@1`'s construction). The
   method used for each chunk is inside the sealed bytes, never beside
   them. `shelf@1` items stay readable; new items are written as
   `shelf@2`.
2. **Content-defined chunks with an index.** Chunks are cut where the
   content says (FastCDC: 16 KiB minimum, 64 KiB average, 256 KiB
   maximum), so an edit or a shared run of bytes lines up with the same
   chunks. Each item has a manifest: its chunks in order and the
   plaintext offset where each begins. A player seeks through the
   manifest. The manifest is sealed like a chunk.
3. **Deduplication inside one library only.**
   - A chunk's id is a keyed hash of its plaintext (BLAKE3 under a
     dedup key derived from the library key). The same bytes in the same
     library give the same id. Across two libraries the ids never match,
     so the server learns nothing about who keeps what.
   - The server sees which of one person's items share chunks. That is
     the cost of decision 3 and is stated in the privacy notice.
   - A chunk is stored once and counted by references. Deleting an item
     removes only chunks nothing else uses, after Recently deleted
     (ADR-0028, decision 4).
4. **Whole-file transforms, lossless and checked.**
   - **JPEG to JPEG XL with reconstruction.** Kept only when decoding
     gives back the original file bit for bit, checked on the device
     before upload. Export and "Open with" hand back the original JPEG.
   - **PNG to lossless JPEG XL, opt-in (the founder, 2026-11-24).** It
     keeps every pixel but not the PNG's bytes, so it is off until the
     person agrees, once, that an exported PNG may differ byte for byte
     from the one imported while showing the same image. Kept only when
     the decoded pixels match exactly, checked on the device. Export
     writes a fresh PNG.
   - **Nothing else in v2.** Recompressing the deflate inside Word
     files, EPUBs and PDFs is fragile. It may come in a later version,
     after its own measurements.
5. **Compression per chunk.**
   - zstd at a fast level on import, so importing on a phone stays
     quick.
   - **Recompaction later:** when the device is charging, on Wi-Fi and
     idle, chunks are recompressed at a high level and replaced. The
     person sees space come back without waiting at import.
   - **Dictionaries per kind** (text, PDF objects, office XML, subtitle
     files), trained from public files, shipped with the app and
     versioned with the format. They matter most for small files.
   - A chunk is kept raw when compressing would not shrink it: films,
     music, archives.
6. **Verified reconstruction, with the explicit PNG exception in decision 4.**
   - Before an original's bytes are dropped from the device or the
     upload, the core rebuilds the file from what will be stored and
     verifies byte identity, except for the opt-in PNG transform in
     decision 4, which verifies pixel identity and its metadata limits.
   - The original's hash is kept, sealed, with the item. Export verifies
     byte identity for byte-preserving formats; a reconstructed PNG is
     verified under the consented transform contract, not against the
     original PNG's byte hash.
   - The core's tests run every transform against a fixed corpus of
     odd files: truncated JPEGs, CMYK, progressive and arithmetic-coded
     JPEGs, empty files, files of exactly one chunk.
7. **Lossy changes are not part of `shelf@2`.** Re-encoding a film to
   AV1 or music to Opus would save far more, but it changes the file,
   costs a phone a lot of battery, and ADR-0028 (decision 6) rules out
   transcoding. A lossy "space saver" would need its own ADR, opt-in per
   item.
8. **The person gets the saving.** The allowance and plans count what is
   stored after `shelf@2`, not the originals' size. Library shows both:
   "12.4 GB of files, using 9.1 GB".
9. **Claims only from measurements.** Library makes no claim like "stores
   more than anyone" or "x times more". A claim about how much it saves
   is published only with the benchmark behind it (what was measured,
   on what files, how) and is reviewed before use. Canada's Competition
   Act applies to performance claims.
10. **Proprietary, on open foundations.** The format, the engine and its
    tuning are Dutiva's code under the workspace's proprietary licence.
    The libraries under it are open source under permissive licences
    (zstd, libjxl, RustCrypto, BLAKE3, FastCDC) and are listed in
    `docs/NOTICES.md`. The engine ships inside every app, so it can be
    taken apart. The advantage is building and tuning it well, not
    keeping it secret. Whether any part is worth a patent is a question
    for a patent agent before anything is published about it.

## Measurements

See [the preserved measurements](../validation/0029-shelf-validation.md#measurements). The mixed public set crossed the founder's 10% gate only when opt-in PNG conversion was included; do not generalize the result to all libraries.

## Consequences

- **Good:** libraries heavy in photos and documents should hold
  noticeably more in the same plan, and the saving goes to the person.
  Nothing about the end-to-end design is given up.
- **Costs:**
  - The format is more complex: manifests, references, recompaction.
    Garbage collection is where storage systems lose data, so it gets
    its own tests before anything ships.
  - Encoding JPEG XL needs libjxl (C++). It has to be built for every
    target and for WebAssembly, or the browser build imports JPEGs
    without the transform and the phone recompacts them later.
  - A library of films gains little. The app must not suggest
    otherwise.
- **Risk:** the real saving may be small. Step 1 decides it.

## Build order

1. **Measure real libraries.** Run `tool/shelf_bench.py` on the
   founder's own library, then on a few volunteers' libraries with their
   consent, run by them, sharing only the report. **Go/no-go:** if a
   typical mixed library saves less than 10%, `shelf@2` ships only
   compression and deduplication, without JPEG XL.
2. **The format in the core** (byte by byte in
   [the `shelf` format spec](../specs/shelf-format.md)): content-defined chunks, manifests, keyed
   chunk ids, zstd per chunk and the round-trip check, with the
   corpus tests. Both bindings.
3. **JPEG XL** on Android, iOS, Linux and the web, with its build sizes
   and import times measured on a modest Android phone.
4. **Recompaction and dictionaries.**
5. **The billing change** (decision 8) once step 2 is in Library.

## Gate 2: JPEG XL (step 3, 2026-11-24)

See [the platform validation and gate](../validation/0029-shelf-validation.md#gate-2-jpeg-xl-step-3-2026-11-24). The approved PNG metadata exception permits dropping DPI and sRGB's own gamma, not other color profiles, chromaticities, text or animation. Android and iOS validation remains open; phone inclusion is not decided until the gate is satisfied.

## Answers from the founder (2026-11-24)

1. **The bar in step 1:** 10%.
2. **Whose libraries:** the founder's, plus a public set of openly
   licensed files chosen to look like a person's library, built by
   `tool/shelf_public_set.py` (third run, above).
3. **A patent search:** no. The advantage is building and tuning the
   engine well (decision 10).
4. **Self-hosting:** allowed (ADR-0028, decision 14). `shelf@2` is the
   same on the person's own server, and deduplication still works
   inside their library.

Settled by the measurements (2026-11-24):

- **How to read the 10% bar:** answered by the founder: over the whole
  library, counting PNG to JPEG XL. The public set saves 10.7%, so
  **step 1 passes and JPEG XL stays**, for JPEG photos (byte for byte)
  and PNG (pixels, opt-in).
- **PNG to lossless JPEG XL in v2:** yes, opt-in (decision 4).
