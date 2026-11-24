#!/usr/bin/env python3
"""The public set for the shelf@2 benchmark (ADR-0029, step 1).

Downloads openly licensed files chosen to look like a person's library and
writes MANIFEST.json beside them: each file's source, link and licence.
Nothing here is shipped; the set is for measuring only.

    python3 tool/shelf_public_set.py <empty folder> [--photos 120] ...

Sources: Wikimedia Commons or, with --archive, the Internet Archive
(photos, screenshots, PDFs, audio; public domain and CC0 only),
Standard Ebooks (EPUB, CC0), the Blender Foundation's open film Big Buck
Bunny (CC BY 3.0).
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import zipfile

UA = "DutivaShelfBench/1.0 (https://dutiva.ca; storage benchmark, one request a second)"
PAUSE = 1.0  # seconds between requests to the same site
COMMONS = "https://commons.wikimedia.org/w/api.php"


def get(url: str, timeout: int = 120) -> bytes:
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    for attempt in range(4):
        time.sleep(PAUSE)
        try:
            with urllib.request.urlopen(req, timeout=timeout) as r:
                return r.read()
        except urllib.error.HTTPError as e:
            if attempt == 3 or e.code not in (429, 500, 502, 503, 504):
                raise
            # Rate limited or busy: wait as asked, else back off.
            wait = e.headers.get("Retry-After", "")
            time.sleep(int(wait) if wait.isdigit() else 30 * (attempt + 1))
        except OSError:
            if attempt == 3:
                raise
            time.sleep(5 * (attempt + 1))
    raise RuntimeError("unreachable")


def commons_files(category: str, mimes: set[str], want: int, max_mb: float) -> list[dict]:
    """Files from a Commons category (and its first-level subcategories)."""
    out: list[dict] = []
    cats = [category]
    seen_cats = set()
    while cats and len(out) < want:
        cat = cats.pop(0)
        if cat in seen_cats:
            continue
        seen_cats.add(cat)
        cont: dict = {}
        while len(out) < want:
            q = {
                "action": "query", "format": "json", "generator": "categorymembers",
                "gcmtitle": cat, "gcmtype": "file|subcat", "gcmlimit": "100",
                "prop": "imageinfo", "iiprop": "url|size|mime|extmetadata",
                "iiextmetadatafilter": "LicenseShortName|Artist", **cont,
            }
            data = json.loads(get(COMMONS + "?" + urllib.parse.urlencode(q)))
            for page in data.get("query", {}).get("pages", {}).values():
                if page.get("ns") == 14 and len(seen_cats) < 12:
                    cats.append(page["title"])
                    continue
                for ii in page.get("imageinfo", []):
                    if ii.get("mime") in mimes and ii.get("size", 0) <= max_mb * 1e6:
                        lic = ii.get("extmetadata", {}).get("LicenseShortName", {}).get("value", "")
                        out.append({"url": ii["url"], "page": ii.get("descriptionurl"),
                                    "licence": lic, "source": "Wikimedia Commons", "bytes": ii["size"]})
            if "continue" not in data:
                break
            cont = data["continue"]
    return out[:want]


def archive_files(query: str, formats: set[str], want: int, max_mb: float, per_item: int = 3) -> list[dict]:
    """Original files from the Internet Archive with an open licence."""
    out: list[dict] = []
    page = 1
    while len(out) < want and page <= 10:
        # Public domain and CC0 only: the simplest licences, and a query
        # the Archive's search answers (an OR of wildcards times out).
        q = {"q": query + " AND licenseurl:*publicdomain*",
             "fl[]": ["identifier", "licenseurl"], "rows": 50, "page": page, "output": "json"}
        docs = json.loads(get("https://archive.org/advancedsearch.php?" + urllib.parse.urlencode(q, doseq=True)))["response"]["docs"]
        if not docs:
            break
        for d in docs:
            if len(out) >= want:
                break
            meta = json.loads(get("https://archive.org/metadata/" + urllib.parse.quote(d["identifier"])))
            n = 0
            for f in meta.get("files", []):
                size = int(f.get("size", 0) or 0)
                if f.get("source") == "original" and f.get("format") in formats and 0 < size <= max_mb * 1e6:
                    out.append({"url": f"https://archive.org/download/{d['identifier']}/{urllib.parse.quote(f['name'])}",
                                "page": f"https://archive.org/details/{d['identifier']}",
                                "licence": d.get("licenseurl", ""), "source": "Internet Archive", "bytes": size})
                    n += 1
                    if n >= per_item or len(out) >= want:
                        break
        page += 1
    return out


def save(folder: str, sub: str, item: dict, data: bytes, manifest: list) -> None:
    os.makedirs(os.path.join(folder, sub), exist_ok=True)
    name = f"{len(manifest):04d}_" + re.sub(r"[^A-Za-z0-9._-]", "_", urllib.parse.unquote(item["url"].rsplit("/", 1)[-1]))[-80:]
    with open(os.path.join(folder, sub, name), "wb") as f:
        f.write(data)
    manifest.append({**item, "file": f"{sub}/{name}", "bytes": len(data)})
    # Written after every file, so a stopped run keeps what it fetched.
    with open(os.path.join(folder, "MANIFEST.json"), "w") as f:
        json.dump(manifest, f, indent=1)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("folder")
    ap.add_argument("--photos", type=int, default=120)
    ap.add_argument("--screenshots", type=int, default=40)
    ap.add_argument("--pdfs", type=int, default=30)
    ap.add_argument("--audio", type=int, default=20)
    ap.add_argument("--books", type=int, default=20)
    ap.add_argument("--archive", action="store_true", help="take photos, screenshots, PDFs and audio from the Internet Archive")
    ap.add_argument("--film", action="store_true", help="add Big Buck Bunny (640x360, about 120 MB)")
    args = ap.parse_args()
    os.makedirs(args.folder, exist_ok=True)
    mpath = os.path.join(args.folder, "MANIFEST.json")
    # A second run adds to the set instead of replacing its manifest.
    manifest: list[dict] = json.load(open(mpath)) if os.path.exists(mpath) else []

    # Wikimedia Commons is the first choice; when it rate-limits this
    # address (it did on 2026-11-24), --archive takes the same kinds from
    # the Internet Archive instead.
    plan = [
        ("photos", "Category:Quality images", {"image/jpeg"}, "mediatype:image AND format:JPEG", {"JPEG"}, args.photos, 15),
        ("screenshots", "Category:Screenshots", {"image/png"}, "mediatype:image AND format:PNG", {"PNG"}, args.screenshots, 8),
        ("pdfs", "Category:PDF files", {"application/pdf"}, "mediatype:texts AND format:PDF", {"Text PDF", "Image Container PDF", "PDF"}, args.pdfs, 20),
        ("audio", "Category:Audio files of music", {"audio/mpeg", "audio/flac", "application/ogg", "audio/ogg"},
         "mediatype:audio", {"VBR MP3", "Flac", "Ogg Vorbis", "128Kbps MP3"}, args.audio, 25),
    ]
    for sub, cat, mimes, aquery, aformats, want, max_mb in plan:
        if not want:
            continue
        items = (archive_files(aquery, aformats, want, max_mb) if args.archive
                 else commons_files(cat, mimes, want, max_mb))
        for item in items:
            try:
                save(args.folder, sub, item, get(item["url"]), manifest)
            except Exception as e:  # noqa: BLE001
                print("skipped", item["url"], e, file=sys.stderr)
        print(sub, sum(1 for m in manifest if m["file"].startswith(sub)), file=sys.stderr)

    if args.books:
        listing = get("https://standardebooks.org/ebooks?view=list&per-page=48").decode()
        paths = sorted(set(re.findall(r'href="(/ebooks/[^"/]+/[^"]+?)"', listing)))
        n = 0
        for p in paths:
            if n >= args.books or p.count("/") < 3:
                continue
            page = get("https://standardebooks.org" + p).decode()
            m = re.search(r'href="([^"]+?(?<!kepub)(?<!_advanced)\.epub)"', page)
            if not m:
                continue
            url = "https://standardebooks.org" + m.group(1)
            try:
                save(args.folder, "books", {"url": url, "page": "https://standardebooks.org" + p,
                                            "licence": "CC0 1.0", "source": "Standard Ebooks"},
                     get(url + "?source=download"), manifest)
                n += 1
            except Exception as e:  # noqa: BLE001
                print("skipped", url, e, file=sys.stderr)
        print("books", n, file=sys.stderr)

    if args.film:
        url = "https://download.blender.org/peach/bigbuckbunny_movies/BigBuckBunny_640x360.m4v.zip"
        z = os.path.join(args.folder, "film.zip")
        with open(z, "wb") as f:
            f.write(get(url, timeout=1800))
        with zipfile.ZipFile(z) as zf:
            for info in zf.infolist():
                if info.filename.lower().endswith((".m4v", ".mp4", ".mov")):
                    save(args.folder, "film", {"url": url, "page": "https://peach.blender.org/",
                                               "licence": "CC BY 3.0 (Blender Foundation)", "source": "Blender Foundation"},
                         zf.read(info), manifest)
        os.remove(z)

    with open(mpath, "w") as f:
        json.dump(manifest, f, indent=1)
    total = sum(m["bytes"] for m in manifest)
    print(f"{len(manifest)} files, {total / 1e6:.1f} MB", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
