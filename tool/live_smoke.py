#!/usr/bin/env python3
"""Unauthenticated live smoke checks for the public Dutiva web surface.

These checks prove only what an anonymous browser can prove: routing, headers,
CORS, legal-page tracker posture and platform app-link metadata. They are a
deployment gate, not a substitute for authenticated end-to-end tests.
"""

from __future__ import annotations

import json
import re
import sys
import urllib.error
import urllib.request

APPS = ["hr", "careers", "press", "ops", "sentinel", "library", "wellness", "invest"]
HR_FUNCTIONS = "https://khtwpxnvziiyplaflwru.supabase.co/functions/v1"
TIMEOUT = 15

failures: list[str] = []
passes = 0


def ok(name: str) -> None:
    global passes
    passes += 1
    print(f"ok {name}")


def fail(name: str, why: str) -> None:
    failures.append(f"{name}: {why}")
    print(f"FAIL {name}: {why}")


def request(url: str, method: str = "GET", headers: dict[str, str] | None = None):
    req = urllib.request.Request(url, method=method, headers=headers or {})
    try:
        with urllib.request.urlopen(req, timeout=TIMEOUT) as res:
            return res.status, dict(res.headers), res.read()
    except urllib.error.HTTPError as e:
        return e.code, dict(e.headers), e.read()
    except Exception as e:  # network failure is a smoke failure
        return 0, {}, str(e).encode()


def check_cors(origin: str) -> None:
    name = f"HR CORS {origin}"
    status, headers, _ = request(
        f"{HR_FUNCTIONS}/support-analytics-event",
        "OPTIONS",
        {
            "Origin": origin,
            "Access-Control-Request-Method": "POST",
            "Access-Control-Request-Headers": "apikey,authorization,content-type,x-client-info",
        },
    )
    allow = headers.get("Access-Control-Allow-Origin", "")
    if status in (200, 204) and allow == origin:
        ok(name)
    else:
        fail(name, f"status {status}, allow-origin {allow!r}")


def check_app(host_app: str) -> None:
    name = f"{host_app} app headers"
    status, headers, body = request(f"https://{host_app}.dutiva.ca/app")
    if status not in (200, 304):
        fail(name, f"status {status}")
        return
    csp = headers.get("Content-Security-Policy", "")
    needed = [
        "frame-ancestors 'none'",
        "object-src 'none'",
        "base-uri 'self'",
        # Every app page may frame the shared model store (ADR-0030).
        "frame-src https://models.dutiva.ca",
    ]
    missing = [piece for piece in needed if piece not in csp]
    hsts = headers.get("Strict-Transport-Security", "")
    if missing:
        fail(name, "CSP missing " + ", ".join(missing))
    elif "includeSubDomains" not in hsts:
        fail(name, f"HSTS lacks includeSubDomains: {hsts!r}")
    elif not body:
        fail(name, "empty body")
    else:
        ok(name)


def check_model_store() -> None:
    name = "shared model-store frame headers"
    status, headers, body = request("https://models.dutiva.ca/frame")
    csp = headers.get("Content-Security-Policy", "")
    problems = []
    if status != 200:
        problems.append(f"status {status}")
    if "https://*.dutiva.ca" not in csp:
        problems.append("frame-ancestors lacks https://*.dutiva.ca")
    if headers.get("Cross-Origin-Resource-Policy") != "same-site":
        problems.append("CORP is not same-site")
    if headers.get("Cross-Origin-Embedder-Policy") != "require-corp":
        problems.append("COEP is not require-corp")
    if not body:
        problems.append("empty body")
    if problems:
        fail(name, "; ".join(problems))
    else:
        ok(name)


def check_site() -> None:
    name = "public legal page posture"
    status, headers, body = request("https://dutiva.ca/legal/privacy")
    text = body.decode("utf-8", "replace").lower()
    banned = ["googletagmanager", "google-analytics", "facebook.net", "hotjar", "plausible.io"]
    found = [host for host in banned if host in text]
    csp = headers.get("Content-Security-Policy", "")
    if status != 200:
        fail(name, f"status {status}")
    elif found:
        fail(name, "tracker host(s) present: " + ", ".join(found))
    elif "script-src 'self'" not in csp:
        fail(name, f"unexpected script policy {csp!r}")
    else:
        ok(name)


def check_app_links() -> None:
    for file in ("assetlinks.json", "apple-app-site-association"):
        name = f"Invest {file}"
        status, _, body = request(f"https://invest.dutiva.ca/.well-known/{file}")
        text = body.decode("utf-8", "replace")
        if status != 200:
            fail(name, f"status {status}")
            continue
        if "REPLACE_WITH" in text:
            fail(name, "placeholder still deployed")
            continue
        try:
            data = json.loads(text)
        except json.JSONDecodeError as e:
            fail(name, f"invalid JSON: {e}")
            continue
        if file == "assetlinks.json":
            fingerprints = [
                fp
                for row in data if isinstance(row, dict)
                for fp in row.get("target", {}).get("sha256_cert_fingerprints", [])
            ]
            if not any(re.fullmatch(r"(?:[0-9A-Fa-f]{2}:){31}[0-9A-Fa-f]{2}", fp or "") for fp in fingerprints):
                fail(name, "no SHA-256 signing fingerprint")
            else:
                ok(name)
        else:
            encoded = json.dumps(data)
            if not re.search(r"[A-Z0-9]{10}\.ca\.dutiva\.dutivaInvest", encoded):
                fail(name, "no Apple Team ID appID")
            else:
                ok(name)


def main() -> int:
    check_cors("https://hr.dutiva.ca")
    check_cors("https://careers.dutiva.ca")
    for app in APPS:
        check_app(app)
    check_model_store()
    check_site()
    check_app_links()
    print(f"live smoke: {passes} passed, {len(failures)} failed")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
