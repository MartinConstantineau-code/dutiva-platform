#!/usr/bin/env python3
"""Re-verify the immutable backend import at its recorded verification revision.

The pins prove a historical transfer. They are not a freeze on the living
`backends/` source of truth: post-cutover fixes intentionally change and add
backend files, and those changes are verified by the product SQL/Deno gates.
"""
import hashlib
import json
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
IMPORT_VERIFICATION_COMMIT = "9374cab5263917857af683e1122b9f9c7a6ee495"

def git(*args):
    return subprocess.check_output(["git", "-C", str(ROOT), *args])

def digest(data):
    return hashlib.sha256(b"blob " + str(len(data)).encode("ascii") + b"\0" + data).hexdigest()

def historical_file(path):
    try:
        return git("show", f"{IMPORT_VERIFICATION_COMMIT}:{path}")
    except subprocess.CalledProcessError:
        raise SystemExit(
            "backend import verification revision is unavailable; "
            "use a clone with the platform history"
        )

# Exact source-pinned parser and synthetic fixture: reviewed, not real keys.
PEM_MARKER_EXCEPTIONS = {
    "backends/hr/supabase/functions/_shared/googleCalendar.test.ts": "5cc9db07a7952565881e4f985975f26c2fec0263d7b18f8e48db8e0e7ada1291",
    "backends/hr/supabase/functions/_shared/googleCalendar.ts": "b5406d423393d05dcbbf61fce72bc2b1a920801780b52663a68457ec92e48b86"
}

def main():
    pins = json.loads(historical_file("backends/sources.json"))
    inventory = json.loads(historical_file("backends/source-blobs.json"))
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
    for entry in git("ls-tree", "-r", "-z", IMPORT_VERIFICATION_COMMIT, "--", "backends").split(b"\0"):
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
        patch = file.get("local_patch")
        expected_digest = file["sha256_git_blob"]
        if patch:
            if not patch.get("reason") or not patch.get("evidence"):
                failures.append("undocumented local patch " + path)
                continue
            expected_digest = patch["sha256_git_blob"]
        if digest(data) != expected_digest:
            failures.append("content " + path)
            continue
        if (re.search(rb"sb_secret_[A-Za-z0-9_-]{20,}", data)
                or (re.search(rb"-----BEGIN (?:[A-Z0-9]+ )?PRIVATE KEY-----", data)
                    and PEM_MARKER_EXCEPTIONS.get(path) != file["sha256_git_blob"])):
            failures.append("possible credential marker " + path)
            continue
        matched += 1
    for product, count in counts.items():
        print(f"{product}: {count} expected")
    print(f"historical import revision {IMPORT_VERIFICATION_COMMIT}")
    print(f"{matched}/{len(expected)} pinned blobs verified; {len(failures)} failures")
    for failure in failures:
        print(failure)
    if failures:
        raise SystemExit(1)

if __name__ == "__main__":
    main()
