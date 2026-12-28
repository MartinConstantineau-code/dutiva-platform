#!/usr/bin/env python3
"""Safe black-box smoke for a rendered compatibility runtime.

This is a boundary smoke, not a product workflow rehearsal. It never invokes a
verify_jwt=false endpoint with a useful payload because some of those routes are
cron/webhook/control-plane actions. Deep workflow evidence belongs to the
operator-approved cutover rehearsal.
"""
from __future__ import annotations

import argparse
import json
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path


def read_env(path: Path) -> dict[str, str]:
    values: dict[str, str] = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line or line.lstrip().startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        values[key] = value
    return values


def request(method: str, url: str, headers: dict[str, str] | None = None, body: bytes | None = None, timeout: int = 10) -> dict:
    req = urllib.request.Request(url, data=body, method=method, headers=headers or {})
    started = time.monotonic()
    try:
        with urllib.request.urlopen(req, timeout=timeout) as res:
            payload = res.read(4096)
            return {"status": res.status, "headers": dict(res.headers), "body_preview": payload.decode("utf-8", "replace"), "elapsed_ms": round((time.monotonic() - started) * 1000)}
    except urllib.error.HTTPError as exc:
        payload = exc.read(4096)
        return {"status": exc.code, "headers": dict(exc.headers), "body_preview": payload.decode("utf-8", "replace"), "elapsed_ms": round((time.monotonic() - started) * 1000)}
    except Exception as exc:
        return {"status": None, "error": type(exc).__name__ + ": " + str(exc), "elapsed_ms": round((time.monotonic() - started) * 1000)}


def check(name: str, condition: bool, detail: dict) -> dict:
    return {"name": name, "ok": bool(condition), "detail": detail}


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--url", required=True, help="public API gateway base URL")
    parser.add_argument("--manifest", required=True)
    parser.add_argument("--env", required=True)
    parser.add_argument("--output")
    args = parser.parse_args()

    base = args.url.rstrip("/")
    env = read_env(Path(args.env))
    anon = env.get("ANON_KEY", "")
    service = env.get("SERVICE_ROLE_KEY", "")
    manifest = json.loads(Path(args.manifest).read_text(encoding="utf-8"))
    functions = manifest["inventory"]["functions"]
    policy = {f["name"]: bool(f["verify_jwt"]) for f in functions}
    checks: list[dict] = []

    if not anon or not service:
        checks.append(check("env-keys-present", False, {"error": "ANON_KEY or SERVICE_ROLE_KEY missing"}))
    else:
        auth = request("GET", base + "/auth/v1/health", {"apikey": anon, "Authorization": "Bearer " + anon})
        checks.append(check("auth-health", auth.get("status") == 200, {"status": auth.get("status"), "error": auth.get("error")}))
        rest = request("GET", base + "/rest/v1/", {"apikey": service, "Authorization": "Bearer " + service})
        checks.append(check("rest-openapi-service-role", rest.get("status") == 200, {"status": rest.get("status"), "error": rest.get("error")}))
        buckets = request("GET", base + "/storage/v1/bucket", {"apikey": service, "Authorization": "Bearer " + service})
        checks.append(check("storage-buckets-service-role", buckets.get("status") == 200, {"status": buckets.get("status"), "error": buckets.get("error")}))

    shared = request("POST", base + "/functions/v1/_shared", body=b"{}", headers={"Content-Type": "application/json"})
    checks.append(check("shared-helper-not-routable", shared.get("status") == 404, {"status": shared.get("status"), "error": shared.get("error")}))

    for name, verify in sorted(policy.items()):
        target = base + "/functions/v1/" + name
        # A 5xx here is the edge runtime reporting a worker that never booted;
        # routing "succeeded" only when the function itself answers (any <500 status).
        options = request("OPTIONS", target, {"Origin": "http://localhost", "Access-Control-Request-Method": "POST"})
        checks.append(check(f"function-routed-options:{name}", (options.get("status") not in {None, 404} and (options.get("status") or 500) < 500), {"status": options.get("status"), "error": options.get("error")}))
        if verify:
            missing = request("POST", target, body=b"{}", headers={"Content-Type": "application/json"})
            checks.append(check(f"gateway-rejects-missing-auth:{name}", missing.get("status") == 401 and "UNAUTHORIZED" in missing.get("body_preview", ""), {"status": missing.get("status"), "error": missing.get("error")}))
            invalid = request("POST", target, body=b"{}", headers={"Content-Type": "application/json", "Authorization": "Bearer invalid.invalid.invalid"})
            checks.append(check(f"gateway-rejects-invalid-auth:{name}", invalid.get("status") == 401 and "UNAUTHORIZED" in invalid.get("body_preview", ""), {"status": invalid.get("status"), "error": invalid.get("error")}))
        else:
            checks.append(check(f"verify-jwtfalse-internal-auth-not-smoked:{name}", True, {"note": "OPTIONS proves routing only; invoke this control/webhook route only in an approved deep rehearsal"}))

    payload = {
        "schema_version": 1,
        "base_url": base,
        "ok": bool(checks) and all(c["ok"] for c in checks),
        "checks": checks,
    }
    text = json.dumps(payload, indent=2, sort_keys=True)
    if args.output:
        Path(args.output).write_text(text + "\n", encoding="utf-8", newline="\n")
    else:
        print(text)
    return 0 if payload["ok"] else 1


if __name__ == "__main__":
    sys.exit(main())
