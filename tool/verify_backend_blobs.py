#!/usr/bin/env python3
"""Verify the pinned backend import against independently read source Git SHA-256 IDs."""
import hashlib
import json
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

def git(*args):
    return subprocess.check_output(["git", "-C", str(ROOT), *args])

def digest(data):
    return hashlib.sha256(b"blob " + str(len(data)).encode("ascii") + b"\0" + data).hexdigest()

def main():
    pins = json.loads((ROOT / "backends/sources.json").read_text())
    inventory = json.loads((ROOT / "backends/source-blobs.json").read_text())
    expected = {}
    counts = {}
    assert inventory["version"] == pins["version"] == 1
    assert len(inventory["sources"]) == len(pins["sources"])
    for source, pin in zip(inventory["sources"], pins["sources"]):
        assert all(source[k] == pin[k] for k in ("product", "repo", "ref"))
        count = 0
        for file in source["files"]:
            path = file["path"]
            assert any(path == p or path.startswith(p + "/") for p in pin["paths"])
            assert not path.startswith("/") and ".." not in path.split("/")
            assert file["mode"] in ("100644", "100755")
            assert re.fullmatch(r"[0-9a-f]{64}", file["sha256_git_blob"])
            full = "backends/" + source["product"] + "/" + path
            assert full not in expected
            expected[full] = file
            count += path.startswith("supabase/")
        assert count == pin["supabase_files"]
        counts[source["product"]] = len(source["files"])

    actual = {}
    for entry in git("ls-tree", "-r", "-z", "HEAD", "--", "backends").split(b"\0"):
        if not entry:
            continue
        header, raw_path = entry.split(b"\t", 1)
        mode, kind, oid = header.decode("ascii").split()
        path = raw_path.decode("utf-8")
        if any(path.startswith("backends/" + product + "/") for product in counts):
            actual[path] = (mode, kind, oid)

    failures = []
    for path in sorted(expected.keys() - actual.keys()):
        failures.append("missing " + path)
    for path in sorted(actual.keys() - expected.keys()):
        failures.append("unexpected " + path)
    matched = 0
    for path in sorted(expected.keys() & actual.keys()):
        mode, kind, oid = actual[path]
        file = expected[path]
        if kind != "blob" or mode != file["mode"]:
            failures.append("mode/type " + path)
            continue
        data = git("cat-file", "blob", oid)
        if digest(data) != file["sha256_git_blob"]:
            failures.append("content " + path)
            continue
        if re.search(rb"-----BEGIN (?:[A-Z0-9]+ )?PRIVATE KEY-----|sb_secret_[A-Za-z0-9_-]{20,}", data):
            failures.append("possible credential marker " + path)
            continue
        matched += 1
    for product, count in counts.items():
        print(f"{product}: {count} expected")
    print(f"{matched}/{len(expected)} pinned blobs verified; {len(failures)} failures")
    for failure in failures:
        print(failure)
    if failures:
        raise SystemExit(1)

if __name__ == "__main__":
    main()
