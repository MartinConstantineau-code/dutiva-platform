# ADR-0029: shelf@2, a Library that keeps more in the same space

**Status:** Accepted (2026-11-24). Step 1
done the same day: the founder's files and a public set measured
(Measurements); with PNG to JPEG XL counted the public set saves 10.7%,
over the 10% bar, so JPEG XL stays.
Step 2 is built (2026-11-24): the format, `shelf_pack.rs`, to the spec,
and the `shelf` domain writing every new item as `shelf@2` (chunks kept
once per library, `shelf@1` items still read, the core's count of what
is stored); the app keeps chunks as files by name. The zstd
encoder was chosen on the public set (183 files, 428 MB; the Internet
Archive refused every audio file, so audio is missing), through
the spec's pipeline: the C library (`zstd` 0.14.5) at level 3 saved
8.5% at 1,007 MB/s on a laptop, ruzstd 0.9.1 (pure Rust) 8.4% at
34 MB/s, most of either from deduplication (the photos held 30 MB of
repeats). In WebAssembly (Node, the same machine) on text-like 64 KiB
chunks: zstd level 3 at 299 MB/s to 24.0% of the size, ruzstd at
72 MB/s to 41.3%. The C library builds and runs for
`wasm32-unknown-unknown` with no imports (about 0.5 MB), and only it
has the high levels step 4 needs: ruzstd 0.9 implements one level.
Step 4's worth is uneven: level 19 over level 3 saved 0.2 MB of
392 MB on the public set (media already compressed) but takes text
from 24.0% to 19.6%, at 13 MB/s natively and 2 MB/s in WebAssembly,
so it belongs on a charging, idle phone, as decided.
The spec's 1 GiB stream (half text-like, half noise) packed in 6.8 s on
the laptop (157 MB/s, 13,429 chunks, stored at 80.4%) and rebuilt with
every chunk and the whole hash checked in 2.5 s.
Step 3 is built for Linux and the browser (2026-11-24); see Gate 2,
below. The phones are not built or measured yet.
Step 4's recompaction is built (2026-11-25; the spec's Recompaction):
the core decides from what the app reports (charging, an unmetered
network, two minutes idle) and rewrites chunks at level 19 when that
saves 2%, each checked before it replaces the file. The browser reports
from its Battery Status and Network Information APIs (Chromium has the
battery one); Library has no device build to report from yet. The
dictionaries per kind are not built.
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

The tool, `tool/shelf_bench.py`, reads a folder read-only and reports,
per kind of file, what each method saves, after a round-trip check. It
prints kinds and sizes, never file names.

First run (2026-11-24): 1,376 files, 106 MB, gathered from a cloud
workspace. This corpus is mostly source text and test fixtures, **not a
person's library**, so it overstates text and understates film:

| Kind | Files | MB | zstd 19 | JPEG XL | Best | Dedup alone |
|---|---|---|---|---|---|---|
| text | 909 | 58.8 | 79.3% | – | 79.3% | 23.1% |
| PDF | 235 | 31.0 | 24.8% | – | 24.8% | 0.8% |
| PNG | 138 | 10.1 | 6.2% | – | 6.2% | 11.3% |
| JPEG | 66 | 4.1 | 22.1% | 25.1% | 30.2% | 2.7% |

Read these as a check that the tool works, not as Library's saving. On the same corpus, PNG to lossless
JPEG XL (same pixels, not the same bytes; `--png-pixels`) saved 32.1%.

Second run (2026-11-24), **the founder's own files**, read-only on his
computer: Pictures held 638 PNGs (140.1 MB) and nothing else of size;
Videos, Music, Documents and Digital Books held no media on the device
(nearly empty, or kept in OneDrive's cloud only). zstd 19 saved 7.0% of
the PNGs and deduplication 1.4%: under the 10% bar. PNG to lossless
JPEG XL (`--png-pixels`, in four shards) kept the pixels of all 638
exactly and saved **31.3%** (140.1 MB to 96.2 MB), at about half a
second a file on the founder's laptop (effort 7). A library of
screenshots is a case decision 4 doesn't help: nearly all its saving is
in PNG to JPEG XL, which v2 leaves out.
JPEG XL's 25% is in line with what is published for that transform; the
JPEGs here are small fixtures.

Third run (2026-11-24), **the public set**, built by
`tool/shelf_public_set.py --archive --film`: 166 files, 499 MB. Wikimedia
Commons rate-limited the cloud machine's address, so photos, screenshots,
PDFs and audio came from the Internet Archive (public domain and CC0
only); books from Standard Ebooks (CC0); the film is Big Buck Bunny
(640x360, CC BY 3.0, Blender Foundation). Each file's source and licence
is in the set's `MANIFEST.json`; the set itself is not kept in the repo.
Only one PDF qualified, so documents are under-represented.

| Kind | Files | MB | zstd 19 | JPEG XL | `shelf@2` (best) |
|---|---|---|---|---|---|
| audio | 17 | 150.8 | 4.8% | – | 4.8% |
| JPEG photos | 98 | 145.3 | 1.1% | 21.0% (88 of 98 restored exactly) | 21.0% |
| film | 1 | 121.3 | 0.5% | – | 0.5% |
| EPUB | 20 | 33.6 | 0.2% | – | 0.2% |
| PNG | 28 | 29.1 | 1.5% | 50.5% (pixels, all 28) | 1.5% |
| PDF | 1 | 19.0 | 1.3% | – | 1.3% |
| **All** | 166 | 499.2 | 2.1% | | **7.9%** |

Deduplication found nothing in this set, as expected for files from
different people; it is measured on real libraries. With PNG to JPEG XL
(pixels) added, the set saves 10.7%.

What the three runs say:
- JPEG XL is nearly all of the saving. Without it, `shelf@2` saves about
  2% on a mixed library.
- Already-compressed files (film, music, EPUB, scanned PDFs) gain almost
  nothing, as the Context expects.
- **The 10% bar, read as written, removes the part that saves the most.**
  The set saves 7.9% with JPEG XL and 2.1% without it. The founder's
  call: see the last open question.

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

**What is built.** libjxl 0.13.0's encoder, in `core/dutiva-jxl` (a C
shim over its API and a cmake build of the source `tool/fetch_libjxl.sh`
pins; the Rust crates that wrap libjxl carry GPL-3.0 code, so the founder
chose the fetch, 2026-11-24), behind the core's `shelf_jxl` feature.
Decoding is `jxl-oxide` 0.12.6 (pure Rust) in every build, the browser's
included, and every transform is checked with it: a transform is kept
only when `jxl-oxide` gives back the original exactly and the JPEG XL
is at least 2% smaller (`shelf_transform.rs`). Two limits came from the
measurements, not from a choice of policy:

- Only sequential JPEGs (SOF0, SOF1) are tried: `jxl-oxide` stops on an
  internal check (a panic, which aborts a release build) rebuilding a
  progressive JPEG.
- A PNG is tried only when a fresh PNG of the same pixels loses nothing
  that changes how it shows: its physical size (DPI) and a gamma that is
  sRGB's own may be dropped (the founder, 2026-11-25); a colour profile,
  another gamma, chromaticities, text or an animation may not.

**Measured** on the public set's images, release build, one thread,
libjxl's default effort (7), on the laptop (x86-64, Linux under WSL):

| Images | Files | Repacked | Before | After | Saved | Per file (average, slowest) |
|---|---|---|---|---|---|---|
| JPEG | 127 | 73 | 249.6 MB | 205.1 MB | 17.8% | 354 ms, 2.2 s |
| PNG (agreed) | 30 | 18 | 21.4 MB | 19.7 MB | 7.8% | 255 ms, 2.3 s |

Of the 54 JPEGs kept as they are: 20 progressive (8.3 MB), 28 that
`jxl-oxide` couldn't rebuild and 4 it rebuilt differently, 2 libjxl
refused. Of the 12 PNGs kept as they are, each carried a colour
profile, chromaticities, text or another chunk a fresh PNG would lose.
With only the pixels allowed (the first rule, 2026-11-24), 7 PNGs were
repacked and they saved 1.9%; allowing DPI and sRGB's gamma took it to
7.8%. The JPEG row, measured again with the PNG change, was the same. Step 1's 21.0% for the photos counted what
libjxl's own decoder gives back; reading with `jxl-oxide` everywhere
costs about 3 points.

**Size added:** libjxl's encoder adds 5.0 MB to Library's native library
on Linux x86-64 (the Flutter bridge, release with LTO: 21.8 MB to
26.8 MB; 2.1 MB more compressed with gzip). `jxl-oxide` adds 1.2 MB to
the browser's core (15.8 MB to 17.1 MB of WebAssembly; 0.4 MB more
compressed), and the browser imports JPEGs and PNGs as they are.

**Not measured:** Android and iOS. Library has no device build yet, and
the founder set the Android build aside for now (2026-11-24), so the
size on arm64 and the import time on a modest phone are gate 2's open
half. Until then, whether the phones keep JPEG XL is not decided.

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
