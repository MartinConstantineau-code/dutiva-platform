#!/usr/bin/env python3
"""Run the complete disposable local Keycloak ADR-0035 rehearsal suite.

Starts a synthetic start-dev container, runs the pairwise, lifecycle, PKCE
consent and outage/erasure rehearsals, aggregates their JSON evidence, and
removes the container. No production project or member data is used.
"""
import json
import os
import subprocess
import sys
import time
import urllib.request

IMAGE = os.environ.get("KEYCLOAK_IMAGE", "quay.io/keycloak/keycloak:latest")
CONTAINER = os.environ.get("KEYCLOAK_REHEARSAL_CONTAINER", "keycloak-rehearsal")
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RESULTS = {
    "pairwise": "/tmp/keycloak-pairwise-rehearsal.json",
    "lifecycle": "/tmp/keycloak-lifecycle-rehearsal.json",
    "pkce_consent": "/tmp/keycloak-pkce-consent-rehearsal.json",
    "erasure_outage": "/tmp/keycloak-erasure-outage-rehearsal.json",
}


def run(command, **kwargs):
    print("+ " + " ".join(command))
    return subprocess.run(command, check=True, **kwargs)


def shell_output(command):
    return subprocess.run(command, check=True, text=True, capture_output=True).stdout


def wait_ready():
    for _ in range(60):
        try:
            urllib.request.urlopen("http://127.0.0.1:8080/realms/master/.well-known/openid-configuration", timeout=2)
            return
        except Exception:
            time.sleep(2)
    raise RuntimeError("Keycloak did not become ready")


def main():
    keep = "--keep-container" in sys.argv
    subprocess.run(["docker", "rm", "-f", CONTAINER], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        run([
            "docker", "run", "-d", "--name", CONTAINER,
            "-p", "127.0.0.1:8080:8080",
            "-e", "KC_BOOTSTRAP_ADMIN_USERNAME=admin",
            "-e", "KC_BOOTSTRAP_ADMIN_PASSWORD=admin",
            IMAGE, "start-dev",
        ], stdout=subprocess.DEVNULL)
        wait_ready()
        env = dict(os.environ, KEYCLOAK_REHEARSAL_CONTAINER=CONTAINER)
        for name, script in [
            ("pairwise", "rehearse_keycloak_pairwise.py"),
            ("lifecycle", "rehearse_keycloak_lifecycle.py"),
            ("pkce_consent", "rehearse_keycloak_pkce_consent.py"),
            ("erasure_outage", "rehearse_keycloak_erasure_outage.py"),
        ]:
            completed = subprocess.run(
                [sys.executable, os.path.join(ROOT, "tool", script)],
                cwd=ROOT, env=env, text=True, capture_output=True,
            )
            print(completed.stdout, end="")
            if completed.stderr:
                print(completed.stderr, end="", file=sys.stderr)
            if completed.returncode:
                raise RuntimeError(f"{name} rehearsal failed with exit {completed.returncode}")

        suites = {}
        passed = failed = 0
        for name, path in RESULTS.items():
            with open(path, encoding="utf-8") as f:
                data = json.load(f)
            suites[name] = data
            passed += sum(1 for item in data["checks"] if item["ok"])
            failed += sum(1 for item in data["checks"] if not item["ok"])
        aggregate = {
            "started": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
            "synthetic_only": True,
            "passed": passed,
            "failed": failed,
            "suites": suites,
        }
        out = "/tmp/keycloak-suite-rehearsal.json"
        with open(out, "w", encoding="utf-8") as f:
            json.dump(aggregate, f, indent=2)
            f.write("\n")
        print(f"Suite complete: {passed} passed, {failed} failed; evidence written to {out}")
        return 1 if failed else 0
    finally:
        if not keep:
            subprocess.run(["docker", "rm", "-f", CONTAINER], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


if __name__ == "__main__":
    raise SystemExit(main())
