#!/usr/bin/env python3
"""Run Library's live S3-shaped provider checks against rclone serve s3.

The fixture is deliberately disposable: a pinned rclone image serving one
temporary local directory, with SigV4 required. It is not a production
deployment and does not prove every provider's consistency/quota behavior; it
proves the core's path-style requests, signatures, object bytes, listing and
wrong-secret refusals against a real HTTP S3 implementation.
"""

import http.client
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time

# rclone v1.76.1, pinned by digest so the fixture cannot drift underneath its evidence.
IMAGE = "rclone/rclone@sha256:62dae32d3bf7a5d665b6bdb184ae8a154f94a4ef3481de0172d9f25768166134"
ACCESS = "provider-test"
SECRET = "provider-secret"
BUCKET = "shelf"


def run(args, **kwargs):
    return subprocess.run(args, check=True, text=True, **kwargs)


def main():
    if shutil.which("docker") is None:
        raise SystemExit("library_s3_provider_test: docker is required")
    root = Path(__file__).resolve().parents[1]
    with tempfile.TemporaryDirectory(prefix="library-s3-provider-") as temp:
        data = Path(temp) / "data"
        (data / BUCKET).mkdir(parents=True)
        if subprocess.run(
            ["docker", "image", "inspect", IMAGE],
            check=False,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        ).returncode != 0:
            run(["docker", "pull", IMAGE], stdout=subprocess.DEVNULL)
        container = subprocess.check_output(
            [
                "docker",
                "run",
                "-d",
                "--rm",
                "--user",
                f"{os.getuid()}:{os.getgid()}",
                "-e",
                "HOME=/tmp",
                "-p",
                "127.0.0.1:0:8080",
                "-v",
                f"{data}:/data",
                IMAGE,
                "serve",
                "s3",
                "--addr",
                ":8080",
                "--auth-key",
                f"{ACCESS},{SECRET}",
                "/data",
            ],
            text=True,
        ).strip()
        try:
            port_line = subprocess.check_output(
                ["docker", "port", container, "8080/tcp"], text=True
            ).strip().splitlines()[0]
            port = port_line.rsplit(":", 1)[1]
            deadline = time.monotonic() + 10
            while True:
                try:
                    probe = http.client.HTTPConnection("127.0.0.1", int(port), timeout=1)
                    probe.request("GET", "/")
                    probe.getresponse().read()
                    probe.close()
                    break
                except OSError:
                    if time.monotonic() >= deadline:
                        raise SystemExit("library_s3_provider_test: rclone fixture did not listen")
                    time.sleep(0.1)
            env = os.environ.copy()
            env["DUTIVA_OWN_E2E"] = f"http://127.0.0.1:{port},{BUCKET},{ACCESS},{SECRET}"
            for test in ("live_round_trip", "live_backup_round_trip"):
                run(
                    [
                        "cargo",
                        "test",
                        "-p",
                        "dutiva-core",
                        "--features",
                        "shelf_own",
                        test,
                        "--",
                        "--ignored",
                        "--nocapture",
                    ],
                    cwd=root,
                    env=env,
                )
        finally:
            subprocess.run(["docker", "stop", container], check=False, capture_output=True)
    print(
        "library_s3_provider_test: live SigV4 round trip, backup restore validation "
        "and incomplete-prefix sweep passed"
    )


if __name__ == "__main__":
    main()
