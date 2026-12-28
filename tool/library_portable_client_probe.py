#!/usr/bin/env python3
"""Live Rust-client probe against the disposable portable Library endpoint."""
import hashlib
import importlib.util
import os
import subprocess
import sys
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location(
    "library_sync_conformance", ROOT / "tool/library_sync_conformance.py"
)
conformance = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(conformance)


def main():
    examples = [
        "library-portable-transport-probe",
        "library-portable-pairing-probe",
        "library-portable-interactive-sync-probe",
    ]
    for example in examples:
        subprocess.run(
            [
                "cargo", "build", "-p", "dutiva-core", "--features", "library",
                "--example", example,
            ],
            cwd=ROOT,
            check=True,
        )
    with conformance.portable_local_fixture() as (endpoints, control, user_id):
        endpoint = endpoints.sync_url.removesuffix("/sync")
        for example in examples:
            # The high-level probe must prove pre-registration key
            # compatibility against an empty inventory. Give it its own
            # disposable member so the low-level transport probe's deliberately
            # envelope-shaped dummy label cannot poison that proof.
            member_id = user_id if example == "library-portable-transport-probe" else str(uuid.uuid4())
            pairing_raw, pairing_text = conformance.pairing_secret()
            control.provision_pairing(member_id, hashlib.sha256(pairing_raw).hexdigest())
            env = os.environ.copy()
            env.update({
                "LIBRARY_PORTABLE_ENDPOINT": endpoint,
                "LIBRARY_PORTABLE_PAIRING_SECRET": pairing_text,
                "LIBRARY_PORTABLE_MEMBER_ID": member_id,
            })
            if example in {"library-portable-pairing-probe", "library-portable-interactive-sync-probe"}:
                second_raw, second_text = conformance.pairing_secret()
                control.provision_pairing(member_id, hashlib.sha256(second_raw).hexdigest())
                env["LIBRARY_PORTABLE_SECOND_PAIRING_SECRET"] = second_text
            if example == "library-portable-pairing-probe":
                env["LIBRARY_PG_ADMIN_URL"] = control.admin_uri
            subprocess.run(
                [str(ROOT / f"target/debug/examples/{example}")],
                cwd=ROOT,
                env=env,
                check=True,
            )
    print("LIBRARY PORTABLE CLIENT PROBE PASSED")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
