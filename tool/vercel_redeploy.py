#!/usr/bin/env python3
"""Rollback the composite web deployment to a previous Vercel deployment.

Vercel keeps the immutable file set of every deployment. This asks Vercel to
redeploy that exact set; it does not rebuild, infer a framework, or mutate the
artifact. The command is deliberately manual: production rollback needs a
known-good deployment id from `vercel ls` or the Vercel dashboard.

Usage:
  VERCEL_TOKEN=... python3 tool/vercel_redeploy.py dpl_... --production
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import time
import urllib.error
import urllib.request

API = "https://api.vercel.com"
PROJECT = "prj_0hIKwqAVVhrI5CLaEJG7xfbl3NTk"
NAME = "dutiva-website"


def request(token: str, path: str, body: dict | None = None) -> dict:
    headers = {"Authorization": f"Bearer {token}"}
    data = None
    if body is not None:
        data = json.dumps(body).encode()
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(API + path, data=data, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=60) as response:
            return json.load(response)
    except urllib.error.HTTPError as error:
        detail = error.read().decode(errors="replace")[:1000]
        raise SystemExit(f"vercel: HTTP {error.code}: {detail}") from error


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("deployment", help="known-good dpl_ deployment id")
    parser.add_argument("--production", action="store_true", help="target production aliases")
    parser.add_argument("--no-wait", action="store_true", help="return after creating the deployment")
    args = parser.parse_args()

    token = os.environ.get("VERCEL_TOKEN")
    if not token:
        raise SystemExit("vercel: VERCEL_TOKEN is not set")

    payload = {
        "name": NAME,
        "project": PROJECT,
        "deploymentId": args.deployment,
    }
    if args.production:
        payload["target"] = "production"

    created = request(token, "/v13/deployments?forceNew=1&skipAutoDetectionConfirmation=1", payload)
    deployment_id = created["id"]
    print(f"created {deployment_id} {created.get('url', '')}")

    if args.no_wait:
        return 0

    deadline = time.time() + 15 * 60
    state = ""
    while time.time() < deadline:
        time.sleep(5)
        deployment = request(token, f"/v13/deployments/{deployment_id}")
        state = deployment.get("readyState", "")
        if state not in {"INITIALIZING", "QUEUED", "BUILDING"}:
            break
    print(f"state {state} {deployment.get('url', '')}")
    return 0 if state == "READY" else 1


if __name__ == "__main__":
    sys.exit(main())
