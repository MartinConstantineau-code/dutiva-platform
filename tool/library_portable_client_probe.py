#!/usr/bin/env python3
"""Live Rust-client probe against the disposable portable Library endpoint."""
import hashlib
import importlib.util
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location(
    "library_sync_conformance", ROOT / "tool/library_sync_conformance.py"
)
conformance = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(conformance)


def main():
    subprocess.run(
        ["cargo", "build", "-p", "dutiva-core", "--features", "library", "--example", "library-portable-transport-probe"],
        cwd=ROOT,
        check=True,
    )
    binary = ROOT / "target/debug/examples/library-portable-transport-probe"
    with conformance.portable_local_fixture() as (endpoints, control, user_id):
        pairing_raw, pairing_text = conformance.pairing_secret()
        control.provision_pairing(user_id, hashlib.sha256(pairing_raw).hexdigest())
        endpoint = endpoints.sync_url.removesuffix("/sync")
        env = os.environ.copy()
        env.update({
            "LIBRARY_PORTABLE_ENDPOINT": endpoint,
            "LIBRARY_PORTABLE_PAIRING_SECRET": pairing_text,
            "LIBRARY_PORTABLE_MEMBER_ID": user_id,
        })
        subprocess.run([str(binary)], cwd=ROOT, env=env, check=True)
    print("LIBRARY PORTABLE CLIENT PROBE PASSED")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
