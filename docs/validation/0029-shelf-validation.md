# Shelf compression and reconstruction validation

Source: [ADR-0029](../archive/adr/0029-shelf-compression-dedup.md). Dated evidence and implementation history preserved from the ADR; not a new decision. Where the record contains a founder-approved condition it remains applicable as referenced by the ADR.

. Step 1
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

