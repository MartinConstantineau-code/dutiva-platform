#!/usr/bin/env python3
"""Rehearse object-byte import into a rendered compatibility runtime.

The file backend stores object bytes at bucket/key paths and their content type
and cache metadata in Linux extended attributes. This script copies bytes into
the storage container, then verifies hashes and repairs those attributes from
the export manifest. Any missing object, hash mismatch or attribute failure is
fatal: a partial object import must never be treated as cutover evidence.
"""
from __future__ import annotations

import argparse
import io
import json
import subprocess
import sys
import tarfile
from pathlib import Path

NODE_VERIFY = r'''
const fs = require('fs');
const crypto = require('crypto');
const {execFileSync} = require('child_process');
let xattr = null;
try { xattr = require('fs-xattr'); } catch (_) {}
const rows = JSON.parse(fs.readFileSync('/tmp/dutiva-storage-objects.json', 'utf8'));
const missing = [];
const mismatched = [];
const attrErrors = [];
let verified = 0;
function setAttr(file, name, value) {
  if (value === undefined || value === null || value === '') return;
  try {
    if (xattr) xattr.setSync(file, name, String(value));
    else execFileSync('setfattr', ['-n', name, '-v', String(value), file], {stdio: 'pipe'});
  } catch (error) {
    attrErrors.push({file, name, error: String(error && error.message ? error.message : error)});
  }
}
for (const row of rows) {
  const file = '/var/lib/storage/' + row.bucket + '/' + row.key + (row.version ? '/' + row.version : '');
  if (!fs.existsSync(file)) { missing.push(row.bucket + '/' + row.key); continue; }
  const digest = crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');
  if (digest !== row.sha256) { mismatched.push({key: row.bucket + '/' + row.key, expected: row.sha256, actual: digest}); continue; }
  setAttr(file, 'user.supabase.content-type', row.content_type);
  setAttr(file, 'user.supabase.cache-control', row.cache_control);
  setAttr(file, 'user.supabase.content-encoding', row.content_encoding);
  setAttr(file, 'user.supabase.etag', row.etag);
  verified++;
}
const result = {verified, missing, mismatched, attrErrors};
console.log(JSON.stringify(result));
if (missing.length || mismatched.length || attrErrors.length) process.exit(2);
'''


def run_compose(compose_dir: Path, args: list[str], data: bytes | None = None, check: bool = True) -> subprocess.CompletedProcess:
    cmd = ["docker", "compose", "exec", "-T"] + args
    res = subprocess.run(cmd, cwd=compose_dir, input=data, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if check and res.returncode != 0:
        raise RuntimeError(f"{' '.join(cmd)} failed ({res.returncode}): {res.stderr.decode('utf-8', 'replace')[:1000]}")
    return res


def safe_key(key: str) -> bool:
    parts = key.split("/")
    return bool(key) and not key.startswith("/") and all(part not in {"", ".", ".."} for part in parts)


def safe_segment(value: str) -> bool:
    return bool(value) and value not in {".", ".."} and "/" not in value and "\\" not in value


def physical_relpath(row: dict) -> str:
    bucket = str(row.get("bucket") or "")
    key = str(row.get("key") or "")
    version = row.get("version")
    if not safe_segment(bucket) or not safe_key(key):
        raise RuntimeError(f"unsafe storage object identity in manifest: {bucket}/{key}")
    path = bucket + "/" + key
    if version:
        version = str(version)
        if not safe_segment(version):
            raise RuntimeError(f"unsafe storage object version in manifest for {path}")
        path += "/" + version
    return path


def object_tar(objects_root: Path, rows: list[dict]) -> bytes:
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w") as tar:
        for row in rows:
            source = objects_root / str(row["bucket"]) / str(row["key"])
            tar.add(source, arcname=physical_relpath(row), recursive=False)
    return buf.getvalue()


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--compose-dir", required=True)
    parser.add_argument("--storage-export", required=True)
    args = parser.parse_args()
    compose_dir = Path(args.compose_dir).resolve()
    export = Path(args.storage_export).resolve()
    manifest_path = export / "storage-manifest.json"
    objects_root = export / "objects"
    if not manifest_path.exists():
        raise RuntimeError(f"missing {manifest_path}")
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    rows = [row for bucket_rows in manifest.get("buckets", {}).values() for row in bucket_rows]
    if not rows:
        print(json.dumps({"verified": 0, "note": "export contains no objects"}, sort_keys=True))
        return 0
    missing_on_host = [row["bucket"] + "/" + row["key"] for row in rows if not (objects_root / row["bucket"] / row["key"]).is_file()]
    if missing_on_host:
        raise RuntimeError("export archive is incomplete on the host: " + json.dumps(missing_on_host[:10]))

    run_compose(compose_dir, ["storage", "sh", "-c", "mkdir -p /var/lib/storage && tar xf - -C /var/lib/storage"], object_tar(objects_root, rows))
    payload = json.dumps(rows, separators=(",", ":")).encode()
    run_compose(compose_dir, ["storage", "sh", "-c", "cat > /tmp/dutiva-storage-objects.json"], payload)
    res = run_compose(compose_dir, ["storage", "node", "-e", NODE_VERIFY], check=False)
    stdout = res.stdout.decode("utf-8", "replace").strip()
    try:
        result = json.loads(stdout.splitlines()[-1]) if stdout else {}
    except Exception:
        result = {"parse_error": stdout[-1000:], "stderr": res.stderr.decode("utf-8", "replace")[-1000:]}
    result["container_exit"] = res.returncode
    print(json.dumps(result, indent=2, sort_keys=True))
    return 0 if res.returncode == 0 else 1


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print("import-storage: " + str(exc), file=sys.stderr)
        sys.exit(1)
