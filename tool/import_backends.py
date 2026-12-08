#!/usr/bin/env python3
"""Stage a pinned, allowlisted backend snapshot. Never deploy or overwrite."""
import argparse
import json
import os
import re
import subprocess
from pathlib import Path, PurePosixPath

import hashlib

# Reviewed parser delimiter and synthetic ABCD fixture; exact source hashes only.
HR_PEM_MARKER_EXCEPTIONS = {
    "supabase/functions/_shared/googleCalendar.test.ts": "5cc9db07a7952565881e4f985975f26c2fec0263d7b18f8e48db8e0e7ada1291",
    "supabase/functions/_shared/googleCalendar.ts": "b5406d423393d05dcbbf61fce72bc2b1a920801780b52663a68457ec92e48b86"
}

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "backends" / "sources.json"


def git(repo, *args):
    return subprocess.check_output(["git", "-C", str(repo), *args])


def safe_path(value):
    p = PurePosixPath(value)
    if p.is_absolute() or not p.parts or any(
        x in ("", ".", "..") or x == ".git" for x in p.parts
    ):
        raise ValueError(f"unsafe source path: {value}")
    if any(x.startswith(".env") or x.endswith((".pem", ".p12", ".key"))
           for x in p.parts):
        raise ValueError(f"potential credential file: {value}")
    return p


def destination(product, path):
    target = ROOT / "backends" / product / path
    for p in (target, *target.parents):
        if p.is_symlink():
            raise ValueError(f"refusing symlink destination: {p}")
        if p == ROOT:
            break
    return target


def collect(source, base):
    repo = base / source["repo"].split("/")[-1]
    ref = source["ref"]
    resolved = git(repo, "rev-parse", "--verify", ref + "^{commit}").decode().strip()
    if resolved != ref:
        raise ValueError(f"{repo}: commit pin mismatch")
    tracked = {}
    for allowed in source["paths"]:
        listing = git(repo, "ls-tree", "-r", "-z", "--full-tree", ref, "--", allowed)
        if not listing:
            raise ValueError(f"{repo}: missing allowlisted path {allowed}")
        for entry in listing.split(b"\0"):
            if not entry:
                continue
            header, raw = entry.split(b"\t", 1)
            mode, kind, oid = header.decode("ascii").split()
            name = raw.decode("utf-8")
            if name != allowed and not name.startswith(allowed + "/"):
                raise ValueError(f"unexpected path: {name}")
            if mode not in ("100644", "100755") or kind != "blob":
                raise ValueError(f"unsupported file mode: {name}")
            safe_path(name)
            tracked[name] = (mode, oid)
    count = sum(p.startswith("supabase/") for p in tracked)
    if count != source["supabase_files"]:
        raise ValueError(f"{repo}: expected {source['supabase_files']} Supabase files, got {count}")
    for name, (mode, oid) in sorted(tracked.items()):
        data = git(repo, "cat-file", "blob", oid)
        digest = hashlib.sha256(b"blob " + str(len(data)).encode("ascii") + b"\0" + data).hexdigest()
        pem_fixture = source["product"] == "hr" and HR_PEM_MARKER_EXCEPTIONS.get(name) == digest
        if (re.search(rb"sb_secret_[A-Za-z0-9_-]{20,}", data)
                or (re.search(rb"-----BEGIN (?:[A-Z0-9]+ )?PRIVATE KEY-----", data) and not pem_fixture)):
            raise ValueError(f"potential credential material in {name}; review before importing")
        yield destination(source["product"], safe_path(name)), data, mode


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source-root", type=Path, required=True,
                        help="directory containing the six local source checkouts")
    parser.add_argument("--product", action="append",
                        choices=("wellness", "invest", "hr", "press", "ops", "sentinel"))
    operation = parser.add_mutually_exclusive_group()
    operation.add_argument("--apply", action="store_true", help="write only missing files")
    operation.add_argument("--verify", action="store_true", help="fail if any file is missing")
    args = parser.parse_args()
    manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
    pending = []
    matches = 0
    for source in manifest["sources"]:
        if args.product and source["product"] not in args.product:
            continue
        for path, data, mode in collect(source, args.source_root.resolve()):
            if path.exists():
                if not path.is_file() or path.read_bytes() != data:
                    raise ValueError(f"conflicting destination: {path.relative_to(ROOT)}")
                if bool(path.stat().st_mode & 0o111) != (mode == "100755"):
                    raise ValueError(f"file mode mismatch: {path.relative_to(ROOT)}")
                matches += 1
            else:
                pending.append((path, data, mode))
    print(f"{matches} matching files, {len(pending)} missing files")
    if args.verify and pending:
        raise SystemExit(1)
    if not args.apply:
        return
    # Complete all preflight checks before writing. Exclusive creation prevents overwrite.
    created = []
    try:
        for path, data, mode in pending:
            path.parent.mkdir(parents=True, exist_ok=True)
            with path.open("xb") as f:
                created.append(path)
                f.write(data)
            os.chmod(path, 0o755 if mode == "100755" else 0o644)
    except BaseException:
        for path in reversed(created):
            path.unlink(missing_ok=True)
        raise
    print(f"Imported {len(created)} files; no deployment performed.")


if __name__ == "__main__":
    main()
