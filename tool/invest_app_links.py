#!/usr/bin/env python3
"""Shared Invest native app-link verification classification."""

import json
import re
import sys

ANDROID_PACKAGE = "ca.dutiva.invest"
IOS_BUNDLE_SUFFIX = ".ca.dutiva.dutivaInvest"
ANDROID_PLACEHOLDER = "REPLACE_WITH_RELEASE_SIGNING_SHA256"
APPLE_TEAM_PLACEHOLDER = "REPLACE_WITH_TEAM_ID"
APPLE_PLACEHOLDER_APPID = f"{APPLE_TEAM_PLACEHOLDER}{IOS_BUNDLE_SUFFIX}"
SHA256_PATTERN = r"(?:[0-9A-Fa-f]{2}:){31}[0-9A-Fa-f]{2}"
TEAM_APPID_PATTERN = rf"[A-Z0-9]{{10}}{re.escape(IOS_BUNDLE_SUFFIX)}"


def assetlink_rows(data) -> list[dict]:
    if not isinstance(data, list):
        return []
    return [row for row in data if isinstance(row, dict)]


def assetlink_targets(data) -> list[dict]:
    return [
        target
        for target in (row.get("target", {}) for row in assetlink_rows(data))
        if isinstance(target, dict)
    ]


def assetlink_fingerprints(data) -> list[str]:
    fingerprints = []
    for target in assetlink_targets(data):
        values = target.get("sha256_cert_fingerprints", [])
        if isinstance(values, list):
            fingerprints.extend(fp for fp in values if isinstance(fp, str))
    return fingerprints


def assetlink_targets_invest(data) -> bool:
    return any(
        target.get("namespace") == "android_app" and target.get("package_name") == ANDROID_PACKAGE
        for target in assetlink_targets(data)
    )


def assetlink_targets_android(data) -> bool:
    return any(target.get("namespace") == "android_app" for target in assetlink_targets(data))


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


def identity_state(values: list[str], placeholder: str, valid_pattern: str) -> str:
    has_placeholder = placeholder in values
    has_valid = any(re.fullmatch(valid_pattern, value) for value in values)
    if has_placeholder and has_valid:
        return "mixed"
    if has_placeholder:
        return "placeholder"
    if has_valid:
        return "valid"
    return "invalid"


def assetlink_identity_state(data) -> str:
    return identity_state(assetlink_fingerprints(data), ANDROID_PLACEHOLDER, SHA256_PATTERN)


def aasa_identity_state(data) -> str:
    return identity_state(aasa_appids(data), APPLE_PLACEHOLDER_APPID, TEAM_APPID_PATTERN)


def read_json(path: str):
    try:
        with open(path, encoding="utf-8") as f:
            return json.loads(f.read()), "ok"
    except (OSError, UnicodeDecodeError, json.JSONDecodeError):
        return None, "bad"


def main() -> int:
    asset_data, asset_json = read_json(sys.argv[1])
    aasa_data, aasa_json = read_json(sys.argv[2])
    aasa_ids = aasa_appids(aasa_data) if aasa_json == "ok" else []
    print(f"asset_json={asset_json}")
    print(f"aasa_json={aasa_json}")
    print("asset_android=" + ("yes" if asset_json == "ok" and assetlink_targets_android(asset_data) else "no"))
    print("asset_invest=" + ("yes" if asset_json == "ok" and assetlink_targets_invest(asset_data) else "no"))
    print("aasa_invest=" + ("yes" if any(appid.endswith(IOS_BUNDLE_SUFFIX) for appid in aasa_ids) else "no"))
    print("asset_identity=" + (assetlink_identity_state(asset_data) if asset_json == "ok" else "invalid"))
    print("aasa_identity=" + (aasa_identity_state(aasa_data) if aasa_json == "ok" else "invalid"))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
