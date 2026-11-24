#!/usr/bin/env python3
"""shelf@2 benchmark (ADR-0029, step 1): how much smaller a library gets.

Reads a folder of a person's real files, read-only, and reports per kind
what each lossless method would save, checked by round trip:
  - zstd per 1 MiB chunk (what shelf@2 can seek in), levels 3 and 19;
  - JPEG to JPEG XL with JPEG reconstruction, restored bit for bit;
  - deduplication inside the library: content-defined chunks (FastCDC,
    64 KiB average) stored once, plus whole duplicate files.
Nothing is written next to the files; only the report is printed. File
names never appear in the report, only kinds and sizes.

    pip install zstandard pillow pillow-jxl-plugin fastcdc
    python3 tool/shelf_bench.py <folder> [--json out.json]
"""

from __future__ import annotations

import argparse
import hashlib
import io
import json
import os
import sys
import time
from collections import defaultdict

import zstandard
from fastcdc import fastcdc

CHUNK = 1 << 20


def kind(head: bytes, name: str) -> str:
    """The file's kind from its bytes, as the core would judge it."""
    if head.startswith(b"%PDF"):
        return "pdf"
    if head.startswith(b"\xff\xd8\xff"):
        return "jpeg"
    if head.startswith(b"\x89PNG"):
        return "png"
    if head[4:8] == b"ftyp":
        return "video" if not head[8:12].startswith(b"M4A") else "audio"
    if head.startswith(b"\x1a\x45\xdf\xa3"):
        return "video"
    if head.startswith(b"ID3") or head[:2] in (b"\xff\xfb", b"\xff\xf3") or head.startswith(b"fLaC") or head.startswith(b"OggS"):
        return "audio"
    if head.startswith(b"PK\x03\x04"):
        n = name.lower()
        if n.endswith(".epub"):
            return "epub"
        if n.endswith((".docx", ".xlsx", ".pptx", ".odt", ".ods")):
            return "office"
        return "zip"
    try:
        head.decode("utf-8")
        return "text"
    except UnicodeDecodeError:
        return "other"


def zstd_chunked(data: bytes, level: int) -> int:
    c = zstandard.ZstdCompressor(level=level)
    d = zstandard.ZstdDecompressor()
    total = 0
    for i in range(0, max(len(data), 1), CHUNK):
        part = data[i : i + CHUNK]
        z = c.compress(part)
        assert d.decompress(z) == part
        # shelf@2 keeps a chunk raw when compressing would not shrink it.
        total += min(len(z), len(part)) + 1
    return total


def jxl_size(data: bytes) -> int | None:
    """JPEG to JPEG XL with reconstruction; None unless restored exactly."""
    try:
        from PIL import Image
        import pillow_jxl  # noqa: F401  (registers the plugin)
        from pillow_jxl import Decoder, Encoder

        im = Image.open(io.BytesIO(data))
        enc = Encoder(mode=im.mode, lossless=True, quality=100, effort=7)
        out = enc(data, im.width, im.height, jpeg_encode=True)
        decoded = Decoder()(out)
        reconstructed, back = decoded[0], decoded[2]
        if reconstructed and back == data:
            return len(out)
    except Exception:  # noqa: BLE001 - any failure means: keep the JPEG
        return None
    return None


def png_pixels_size(data: bytes) -> int | None:
    """PNG to lossless JPEG XL: the same pixels, not the same bytes.

    Measured only (ADR-0029, decision 4 keeps it out of v2); None unless
    the decoded pixels match exactly.
    """
    try:
        from PIL import Image
        import pillow_jxl  # noqa: F401
        from pillow_jxl import Decoder, Encoder

        im = Image.open(io.BytesIO(data))
        im.load()
        if im.mode not in ("RGB", "RGBA", "L", "LA"):
            im = im.convert("RGBA" if "A" in im.getbands() else "RGB")
        enc = Encoder(mode=im.mode, lossless=True, quality=100, effort=7)
        out = enc(im.tobytes(), im.width, im.height, jpeg_encode=False)
        back = Decoder()(out)[2]
        if back == im.tobytes():
            return len(out)
    except Exception:  # noqa: BLE001 - any failure means: keep the PNG
        return None
    return None


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("folder")
    ap.add_argument("--json")
    ap.add_argument("--png-pixels", action="store_true", help="also measure PNG to lossless JPEG XL (same pixels, not bytes)")
    ap.add_argument("--only", help="measure one kind only (e.g. png)")
    ap.add_argument("--shard", default="0/1", help="i/n: every n-th file from the i-th, to split a long run")
    ap.add_argument("--max-mb", type=int, default=2048, help="skip files above this size")
    args = ap.parse_args()

    stats: dict[str, dict[str, int]] = defaultdict(lambda: defaultdict(int))
    seen_files: set[bytes] = set()
    seen_chunks: set[bytes] = set()
    timing = defaultdict(float)
    shard, shards = (int(x) for x in args.shard.split("/"))
    seq = -1

    for root, dirs, files in os.walk(args.folder):
        dirs.sort()
        for name in sorted(files):
            seq += 1
            if seq % shards != shard:
                continue
            path = os.path.join(root, name)
            try:
                if os.path.getsize(path) > args.max_mb * 1024 * 1024 or os.path.islink(path):
                    continue
                with open(path, "rb") as f:
                    data = f.read()
            except OSError:
                continue
            k = kind(data[:16], name)
            if args.only and k != args.only:
                continue
            s = stats[k]
            n = len(data)
            s["files"] += 1
            s["bytes"] += n

            digest = hashlib.blake2b(data, digest_size=32).digest()
            if digest in seen_files:
                s["dup_file_bytes"] += n
            seen_files.add(digest)

            t = time.perf_counter()
            new = 0
            for c in fastcdc(data, avg_size=64 * 1024, fat=True, hf=hashlib.blake2b):
                if c.hash not in seen_chunks:
                    seen_chunks.add(c.hash)
                    new += c.length
            s["after_dedup"] += new
            timing["dedup"] += time.perf_counter() - t

            t = time.perf_counter()
            s["zstd3"] += zstd_chunked(data, 3)
            timing["zstd3"] += time.perf_counter() - t
            t = time.perf_counter()
            z19 = zstd_chunked(data, 19)
            timing["zstd19"] += time.perf_counter() - t
            s["zstd19"] += z19

            best = z19
            if k == "jpeg":
                t = time.perf_counter()
                j = jxl_size(data)
                timing["jxl"] += time.perf_counter() - t
                if j is not None:
                    s["jxl_ok"] += 1
                    s["jxl"] += j
                    best = min(best, j)
                else:
                    s["jxl"] += n
            if k == "png" and args.png_pixels:
                t = time.perf_counter()
                j = png_pixels_size(data)
                timing["png_jxl"] += time.perf_counter() - t
                s["jxl"] += j if j is not None else min(n, z19)
                s["jxl_ok"] += j is not None
            s["best"] += best

    total = sum(s["bytes"] for s in stats.values())
    if not total:
        print("No files read.")
        return 1
    rows = []
    print(f"{'kind':8} {'files':>6} {'MB':>9} {'zstd3':>7} {'zstd19':>7} {'jxl':>7} {'best':>7} {'dedup':>7}")
    for k, s in sorted(stats.items(), key=lambda kv: -kv[1]["bytes"]):
        b = s["bytes"]
        pct = lambda v: f"{100 * (1 - v / b):6.1f}%" if b else "   -  "  # noqa: E731
        jx = pct(s["jxl"]) if s["jxl"] else "   -   "
        print(f"{k:8} {s['files']:6} {b / 1e6:9.1f} {pct(s['zstd3'])} {pct(s['zstd19'])} {jx} {pct(s['best'])} {pct(s['after_dedup'])}")
        rows.append({"kind": k, **s})
    best = sum(s["best"] for s in stats.values())
    dedup = sum(s["after_dedup"] for s in stats.values())
    print(f"{'all':8} {sum(s['files'] for s in stats.values()):6} {total / 1e6:9.1f}"
          f" {'':7} {'':7} {'':7} {100 * (1 - best / total):6.1f}% {100 * (1 - dedup / total):6.1f}%")
    print("Saved = share of the original size. 'best' takes the smaller of zstd 19 and JPEG XL per file;"
          " 'dedup' alone, before compression. Seconds:", {k: round(v, 1) for k, v in timing.items()})
    if args.json:
        with open(args.json, "w") as f:
            json.dump({"rows": rows, "timing": timing}, f, indent=1)
    return 0


if __name__ == "__main__":
    sys.exit(main())
