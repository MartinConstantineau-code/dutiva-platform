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
deferrals: list[str] = []
passes = 0


def ok(name: str) -> None:
    global passes
    passes += 1
    print(f"ok {name}")


def fail(name: str, why: str) -> None:
    failures.append(f"{name}: {why}")
    print(f"FAIL {name}: {why}")


def defer(name: str, why: str) -> None:
    deferrals.append(f"{name}: {why}")
    print(f"deferred {name}: {why}")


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


def assetlink_rows(data) -> list[dict]:
    if not isinstance(data, list):
        return []
    return [row for row in data if isinstance(row, dict)]


def assetlink_fingerprints(data) -> list[str]:
    fingerprints = []
    for row in assetlink_rows(data):
        target = row.get("target", {})
        values = target.get("sha256_cert_fingerprints", []) if isinstance(target, dict) else []
        if isinstance(values, list):
            fingerprints.extend(fp for fp in values if isinstance(fp, str))
    return fingerprints


def assetlink_targets_invest(data) -> bool:
    for row in assetlink_rows(data):
        target = row.get("target", {})
        if (
            isinstance(target, dict)
            and target.get("namespace") == "android_app"
            and target.get("package_name") == "ca.dutiva.invest"
        ):
            return True
    return False


def aasa_appids(data) -> list[str]:
    if not isinstance(data, dict):
        return []
    applinks = data.get("applinks", {})
    details = applinks.get("details", []) if isinstance(applinks, dict) else []
    if not isinstance(details, list):
        return []
    appids = []
    for row in details:
        values = row.get("appIDs", []) if isinstance(row, dict) else []
        if isinstance(values, list):
            appids.extend(appid for appid in values if isinstance(appid, str))
    return appids


def validate_assetlinks(name: str, data) -> None:
    fingerprints = assetlink_fingerprints(data)
    if any(re.fullmatch(r"(?:[0-9A-Fa-f]{2}:){31}[0-9A-Fa-f]{2}", fp) for fp in fingerprints):
        ok(name)
    else:
        fail(name, "no SHA-256 signing fingerprint")


def validate_aasa(name: str, data) -> None:
    appids = aasa_appids(data)
    if any(re.fullmatch(r"[A-Z0-9]{10}\.ca\.dutiva\.dutivaInvest", appid) for appid in appids):
        ok(name)
    else:
        fail(name, "no Apple Team ID appID")


def check_app_links() -> None:
    texts: dict[str, str] = {}
    parsed: dict[str, object] = {}
    for file in ("assetlinks.json", "apple-app-site-association"):
        name = f"Invest {file}"
        status, _, body = request(f"https://invest.dutiva.ca/.well-known/{file}")
        text = body.decode("utf-8", "replace")
        if status != 200:
            fail(name, f"status {status}")
            continue
        try:
            parsed[file] = json.loads(text)
            texts[file] = text
        except json.JSONDecodeError as e:
            fail(name, f"invalid JSON: {e}")
    if len(parsed) != 2:
        return

    assetlinks = parsed["assetlinks.json"]
    aasa = parsed["apple-app-site-association"]
    shape_ok = True
    if not assetlink_targets_invest(assetlinks):
        fail("Invest assetlinks.json", "no ca.dutiva.invest Android target")
        shape_ok = False
    if not any(appid.endswith(".ca.dutiva.dutivaInvest") for appid in aasa_appids(aasa)):
        fail("Invest apple-app-site-association", "no ca.dutiva.dutivaInvest appID")
        shape_ok = False
    if not shape_ok:
        return

    placeholders = {file: "REPLACE_WITH" in text for file, text in texts.items()}
    if all(placeholders.values()):
        defer(
            "Invest native app links",
            "release signing fingerprint and Apple Team ID intentionally pending",
        )
        return
    if any(placeholders.values()):
        fail("Invest native app links", "partial migration: exactly one file still has a placeholder")
        return

    validate_assetlinks("Invest assetlinks.json", assetlinks)
    validate_aasa("Invest apple-app-site-association", aasa)


def main() -> int:
    check_cors("https://hr.dutiva.ca")
    check_cors("https://careers.dutiva.ca")
    for app in APPS:
        check_app(app)
    check_model_store()
    check_site()
    check_app_links()
    print(f"live smoke: {passes} passed, {len(failures)} failed, {len(deferrals)} deferred")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
