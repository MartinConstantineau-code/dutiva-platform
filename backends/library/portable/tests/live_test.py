#!/usr/bin/env python3
"""Portable-local live smoke through the endpoint-neutral conformance runner."""
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[4]


def main():
    fixture = Path(tempfile.mkdtemp(prefix="library-portable-conformance-"))
    report = fixture / "report.json"
    result = subprocess.run([
        sys.executable,
        str(ROOT / "tool/library_sync_conformance.py"),
        "--profile", "portable-local",
        "--fixture-dir", str(fixture),
        "--report", str(report),
    ])
    if result.returncode == 0:
        print("LIBRARY PORTABLE LIVE SMOKE PASSED")
    print(f"portable conformance report: {report}")
    return result.returncode


if __name__ == "__main__":
    raise SystemExit(main())
