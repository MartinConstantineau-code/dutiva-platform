#!/usr/bin/env python3
"""Export every reachable Supabase Storage object without writing credentials to disk."""
from __future__ import annotations

import argparse
import hashlib
import json
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path


def api(base: str, key: str, method: str, path: str, body: dict | None = None) -> tuple[int, bytes]:
    data = None if body is None else json.dumps(body).encode()
    headers = {"apikey": key, "Authorization": "Bearer " + key}
    if body is not None:
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(base.rstrip("/") + path, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=60) as res:
            return res.status, res.read()
    except urllib.error.HTTPError as exc:
        return exc.code, exc.read()


def safe_key(key: str) -> bool:
    parts = key.split("/")
    return bool(key) and not key.startswith("/") and all(part not in {"", ".", ".."} for part in parts)


def list_entries(base: str, key: str, bucket: str, prefix: str) -> list[dict]:
    entries: list[dict] = []
    offset = 0
    while True:
        status, payload = api(base, key, "POST", f"/storage/v1/object/list/{urllib.parse.quote(bucket, safe='')}", {
            "prefix": prefix,
            "limit": 1000,
            "offset": offset,
            "sortBy": {"column": "name", "order": "asc"},
        })
        if status != 200:
            raise RuntimeError(f"list {bucket}/{prefix!r} failed with HTTP {status}: {payload[:300]!r}")
        page = json.loads(payload)
        if not isinstance(page, list):
            raise RuntimeError(f"list {bucket}/{prefix!r} returned non-array JSON")
        entries.extend(page)
        if len(page) < 1000:
            return entries
        offset += len(page)


def walk(base: str, key: str, bucket: str, prefix: str = "") -> list[tuple[str, dict]]:
    found: list[tuple[str, dict]] = []
    for entry in list_entries(base, key, bucket, prefix):
        name = entry.get("name")
        if not isinstance(name, str) or not name:
            continue
        object_key = name if name.startswith(prefix) else prefix + name
        # Folder rows have no object id. Their names are path components relative to prefix.
        if entry.get("id") is None:
            folder = name if name.startswith(prefix) else prefix + name
            if not folder.endswith("/"):
                folder += "/"
            found.extend(walk(base, key, bucket, folder))
        elif safe_key(object_key):
            found.append((object_key, entry))
    return sorted(dict(found).items())


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--url", required=True, help="Supabase API base URL")
    parser.add_argument("--service-key", required=True)
    parser.add_argument("--out", required=True)
    args = parser.parse_args()

    out = Path(args.out)
    objects_root = out / "objects"
    objects_root.mkdir(parents=True, exist_ok=True)
    status, payload = api(args.url, args.service_key, "GET", "/storage/v1/bucket")
    if status != 200:
        raise RuntimeError(f"bucket listing failed with HTTP {status}: {payload[:300]!r}")
    buckets = json.loads(payload)
    (out / "buckets.json").write_text(json.dumps(buckets, indent=2, sort_keys=True) + "\n", encoding="utf-8", newline="\n")

    manifest = {"schema_version": 1, "buckets": {}, "object_count": 0, "byte_count": 0}
    for bucket_row in buckets:
        bucket = bucket_row.get("id") or bucket_row.get("name")
        if not bucket:
            continue
        versioning = bucket_row.get("versioning_status") or bucket_row.get("versioningStatus")
        if versioning and str(versioning).upper() != "DISABLED":
            raise RuntimeError(
                f"bucket {bucket} has versioning status {versioning}; this compatibility export does not yet prove noncurrent-version bytes"
            )
        bucket_manifest = []
        for object_key, listing in walk(args.url, args.service_key, bucket):
            if listing.get("is_delete_marker"):
                raise RuntimeError(f"delete-marker row reached the current-object export for {bucket}/{object_key}")
            if listing.get("is_versioned") or listing.get("archived_at"):
                raise RuntimeError(f"versioned object row reached the unversioned-bucket export for {bucket}/{object_key}")
            encoded = urllib.parse.quote(object_key, safe="/")
            status, data = api(args.url, args.service_key, "GET", f"/storage/v1/object/authenticated/{urllib.parse.quote(bucket, safe='')}/{encoded}")
            if status != 200:
                raise RuntimeError(f"download {bucket}/{object_key} failed with HTTP {status}: {data[:300]!r}")
            target = objects_root / bucket / object_key
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(data)
            digest = hashlib.sha256(data).hexdigest()
            metadata = listing.get("metadata") if isinstance(listing.get("metadata"), dict) else {}
            bucket_manifest.append({
                "bucket": bucket,
                "key": object_key,
                "version": listing.get("version"),
                "id": listing.get("id"),
                "bytes": len(data),
                "sha256": digest,
                "metadata": metadata,
                "content_type": metadata.get("mimetype") or metadata.get("contentType") or metadata.get("content_type"),
                "cache_control": metadata.get("cacheControl") or metadata.get("cache_control"),
                "content_encoding": metadata.get("contentEncoding") or metadata.get("content_encoding"),
                "etag": listing.get("etag") or metadata.get("eTag") or metadata.get("etag"),
            })
            manifest["object_count"] += 1
            manifest["byte_count"] += len(data)
        manifest["buckets"][bucket] = bucket_manifest
    (out / "storage-manifest.json").write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps({"objects": manifest["object_count"], "bytes": manifest["byte_count"]}, sort_keys=True))
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print("export-storage: " + str(exc), file=sys.stderr)
        sys.exit(1)
