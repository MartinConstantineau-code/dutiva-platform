#!/usr/bin/env python3
"""Scan committed lockfiles against the OSV API.

This is deliberately dependency-free so it can run in the small Python CI
image. It scans the exact locked versions, not floating version ranges, and
therefore answers the release question: does this commit's artifact input set
carry a known vulnerability?
"""

from __future__ import annotations

import json
import re
import sys
from datetime import date
try:
    import tomllib
except ModuleNotFoundError:  # Python < 3.11 on a developer machine; CI uses 3.13.
    tomllib = None
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ACCEPTANCES = ROOT / "tool/osv-unmaintained-acceptances.json"


def add(packages: set[tuple[str, str, str]], ecosystem: str, name: str, version: str) -> None:
    name = name.strip()
    version = version.strip().lstrip("v")
    if name and version and re.fullmatch(r"[A-Za-z0-9.+-]+", version):
        packages.add((ecosystem, name, version))


def cargo(packages: set[tuple[str, str, str]]) -> None:
    lock = ROOT / "Cargo.lock"
    if lock.exists():
        text = lock.read_text()
        if tomllib is not None:
            data = tomllib.loads(text)
            for package in data.get("package", []):
                add(packages, "crates.io", package.get("name", ""), package.get("version", ""))
        else:
            for section in text.split("[[package]]")[1:]:
                name = re.search(r'^name = "([^"]+)"', section, re.M)
                version = re.search(r'^version = "([^"]+)"', section, re.M)
                if name and version:
                    add(packages, "crates.io", name.group(1), version.group(1))


def pubspec(packages: set[tuple[str, str, str]], path: Path) -> None:
    if not path.exists():
        return
    in_packages = False
    current: str | None = None
    versions: dict[str, str] = {}
    for line in path.read_text().splitlines():
        if line == "packages:":
            in_packages = True
            continue
        if in_packages and line and not line.startswith(" "):
            break
        if not in_packages:
            continue
        package = re.match(r"^  ([^ :][^:]*):$", line)
        if package:
            current = package.group(1).strip()
            continue
        version = re.match(r'^    version: "?([^"\n]+)"?\s*$', line)
        if current and version:
            versions[current] = version.group(1)
            current = None
    for name, version in versions.items():
        add(packages, "Pub", name, version)


def package_lock(packages: set[tuple[str, str, str]], path: Path) -> None:
    if not path.exists():
        return
    data = json.loads(path.read_text())
    for key, package in data.get("packages", {}).items():
        if not key.startswith("node_modules/") or "/node_modules/" in key:
            continue
        add(packages, "npm", key.removeprefix("node_modules/"), str(package.get("version", "")))


def deno_lock(packages: set[tuple[str, str, str]], path: Path) -> None:
    if not path.exists():
        return
    data = json.loads(path.read_text())
    for key in data.get("npm", {}):
        if "@" in key[1:]:
            name, version = key.rsplit("@", 1)
            add(packages, "npm", name, version)


def collect() -> set[tuple[str, str, str]]:
    packages: set[tuple[str, str, str]] = set()
    cargo(packages)
    pubspec(packages, ROOT / "pubspec.lock")
    pubspec(packages, ROOT / "packages/dutiva_bridge/cargokit/build_tool/pubspec.lock")
    package_lock(packages, ROOT / "tool/hr-vitest/package-lock.json")
    for path in (ROOT / "backends").glob("*/supabase/functions/deno.lock"):
        deno_lock(packages, path)
    for path in (ROOT / "tool").glob("backend-deno-*.lock"):
        deno_lock(packages, path)
    return packages


def query_batch(chunk: list[tuple[str, str, str]]) -> list[dict]:
    queries = [
        {"package": {"name": name, "ecosystem": ecosystem}, "version": version}
        for ecosystem, name, version in chunk
    ]
    request = urllib.request.Request(
        "https://api.osv.dev/v1/querybatch",
        data=json.dumps({"queries": queries}).encode(),
        headers={"Content-Type": "application/json", "User-Agent": "dutiva-platform-osv-scan"},
    )
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            return json.load(response)["results"]
    except urllib.error.HTTPError as error:
        detail = error.read().decode(errors="replace")[:500]
        raise SystemExit(f"osv: HTTP {error.code}: {detail}") from error


def vulnerability_details(vulnerability_id: str) -> dict:
    try:
        with urllib.request.urlopen(
            f"https://api.osv.dev/v1/vulns/{vulnerability_id}", timeout=30
        ) as response:
            return json.load(response)
    except (OSError, urllib.error.HTTPError):
        return {}


def accepted_unmaintained() -> set[tuple[str, str, str]]:
    if not ACCEPTANCES.exists():
        return set()
    today = date.today().isoformat()
    accepted = set()
    for item in json.loads(ACCEPTANCES.read_text()).get("acceptances", []):
        if item.get("review_after", "") >= today:
            accepted.add((item.get("id", ""), item.get("package", ""), item.get("version", "")))
    return accepted


def main() -> int:
    packages = sorted(collect())
    if not packages:
        print("osv: no locked packages found", file=sys.stderr)
        return 2

    accepted = accepted_unmaintained()
    accepted_seen: list[str] = []
    findings: list[str] = []
    informational: list[str] = []
    for start in range(0, len(packages), 400):
        chunk = packages[start : start + 400]
        for package, result in zip(chunk, query_batch(chunk)):
            vulnerabilities = result.get("vulns") or []
            for vulnerability in vulnerabilities:
                aliases = ",".join(vulnerability.get("aliases", [])[:3])
                label = vulnerability.get("id", "unknown")
                if aliases:
                    label += f" ({aliases})"
                line = f"{package[1]}@{package[2]} [{package[0]}]: {label}"
                details = dict(vulnerability)
                if "affected" not in details and details.get("id"):
                    details.update(vulnerability_details(details["id"]))
                affected = details.get("affected") or []
                informational_only = bool(affected) and all(
                    (item.get("database_specific") or {}).get("informational") == "unmaintained"
                    for item in affected
                )
                key = (vulnerability.get("id", ""), package[1], package[2])
                if informational_only and key in accepted:
                    accepted_seen.append(line)
                elif informational_only:
                    informational.append(line)
                else:
                    findings.append(line)

    print(f"osv: scanned {len(packages)} locked packages")
    if accepted_seen:
        print(
            "osv: accepted unmaintained advisories: "
            f"{len(accepted_seen)} (tool/osv-unmaintained-acceptances.json)"
        )
    for line in informational:
        print(f"osv: informational, not release-blocking: {line}")
    if findings:
        print("osv: known vulnerabilities found")
        for finding in findings:
            print(f"  {finding}")
        return 1
    print("osv: no known vulnerabilities found")
    return 0


if __name__ == "__main__":
    sys.exit(main())
