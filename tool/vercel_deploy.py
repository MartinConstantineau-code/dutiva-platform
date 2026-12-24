#!/usr/bin/env python3
"""Deploy an assembled Vercel project through Vercel's documented REST API.

This replaces the unpinned Vercel CLI at deployment time. It uses only the
Python standard library: every file is uploaded under its SHA-1 digest, the
deployment references those exact digests, and the deployment is polled to a
terminal state before this script exits.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import posixpath
import ssl
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

TERMINAL_FAILURES = {"ERROR", "CANCELED"}
TERMINAL_SUCCESS = {"READY"}


class DeployError(RuntimeError):
    pass


def scrub(text: object, token: str) -> str:
    value = str(text)
    return value.replace(token, "[redacted]") if token else value


def read_json(path: Path) -> dict:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise DeployError(f"cannot read {path}: {exc}") from exc


def staged_files(root: Path) -> list[Path]:
    files: list[Path] = []
    for path in sorted(root.rglob("*")):
        rel = path.relative_to(root)
        if rel.parts and rel.parts[0] == ".vercel":
            continue
        if path.is_symlink():
            raise DeployError(f"refusing symlink in deployment input: {rel}")
        if path.is_file():
            files.append(path)
        elif not path.is_dir():
            raise DeployError(f"refusing non-regular file in deployment input: {rel}")
    if not files:
        raise DeployError(f"{root} has no files to deploy")
    return files


def api_path(path: str, query: dict[str, str]) -> str:
    encoded = urllib.parse.urlencode(query)
    return f"{path}?{encoded}" if encoded else path


class VercelApi:
    def __init__(self, token: str, team_id: str, api_base: str, opener=None):
        self.token = token
        self.team_id = team_id
        self.api_base = api_base.rstrip("/")
        self.opener = opener or urllib.request.build_opener()

    def url(self, path: str) -> str:
        return self.api_base + api_path(path, {"teamId": self.team_id})

    def request(self, req: urllib.request.Request, what: str, retrying: bool) -> tuple[int, bytes]:
        attempts = 3 if retrying else 1
        for attempt in range(attempts):
            try:
                with self.opener.open(req, timeout=60) as res:
                    return res.status, res.read()
            except urllib.error.HTTPError as exc:
                body = exc.read()
                if retrying and attempt + 1 < attempts and exc.code in {408, 409, 425, 429} | set(range(500, 600)):
                    time.sleep(1 + attempt)
                    continue
                raise DeployError(
                    f"{what} failed with HTTP {exc.code}: {scrub(body.decode('utf-8', 'replace'), self.token)}"
                ) from exc
            except (urllib.error.URLError, TimeoutError, ssl.SSLError) as exc:
                if retrying and attempt + 1 < attempts:
                    time.sleep(1 + attempt)
                    continue
                raise DeployError(f"{what} failed: {scrub(exc, self.token)}") from exc
        raise AssertionError("unreachable")

    def upload_file(self, data: bytes, rel: str, digest: str, size: int) -> None:
        req = urllib.request.Request(
            self.url("/v2/files"),
            data=data,
            method="POST",
            headers={
                "Authorization": f"Bearer {self.token}",
                "Content-Type": "application/octet-stream",
                "Content-Length": str(size),
                "x-vercel-digest": digest,
            },
        )
        status, _ = self.request(req, f"uploading {rel}", retrying=True)
        if status != 200:
            raise DeployError(f"uploading {rel} returned HTTP {status}")

    def create_deployment(self, payload: dict) -> dict:
        data = json.dumps(payload, separators=(",", ":")).encode()
        req = urllib.request.Request(
            self.api_base + api_path(
                "/v13/deployments",
                {
                    "teamId": self.team_id,
                    "forceNew": "1",
                    "skipAutoDetectionConfirmation": "1",
                },
            ),
            data=data,
            method="POST",
            headers={
                "Authorization": f"Bearer {self.token}",
                "Content-Type": "application/json",
                "Content-Length": str(len(data)),
            },
        )
        status, body = self.request(req, "creating the deployment", retrying=False)
        if status not in {200, 201}:
            raise DeployError(f"creating the deployment returned HTTP {status}: {scrub(body, self.token)}")
        try:
            answer = json.loads(body.decode())
        except json.JSONDecodeError as exc:
            raise DeployError("creating the deployment returned non-JSON") from exc
        if not isinstance(answer, dict) or not answer.get("id"):
            raise DeployError(f"creating the deployment returned no id: {scrub(answer, self.token)}")
        return answer

    def deployment(self, deployment_id: str) -> dict:
        quoted = urllib.parse.quote(deployment_id, safe="")
        req = urllib.request.Request(
            self.url(f"/v13/deployments/{quoted}"),
            method="GET",
            headers={"Authorization": f"Bearer {self.token}"},
        )
        status, body = self.request(req, "reading the deployment", retrying=True)
        if status != 200:
            raise DeployError(f"reading the deployment returned HTTP {status}")
        try:
            answer = json.loads(body.decode())
        except json.JSONDecodeError as exc:
            raise DeployError("reading the deployment returned non-JSON") from exc
        if not isinstance(answer, dict):
            raise DeployError("reading the deployment returned a non-object")
        return answer


def deployment_state(body: dict) -> str:
    return str(body.get("readyState") or body.get("state") or "").upper()


def deploy(
    stage: Path,
    production: bool,
    token: str,
    api_base: str,
    timeout: int,
    opener=None,
    poll_interval: float = 2,
) -> tuple[str, str]:
    link = read_json(stage / ".vercel" / "project.json")
    project_id = str(link.get("projectId") or "")
    team_id = str(link.get("orgId") or "")
    project_name = str(link.get("projectName") or "")
    if not project_id or not team_id or not project_name:
        raise DeployError(".vercel/project.json must name projectId, orgId and projectName")

    api = VercelApi(token, team_id, api_base, opener=opener)
    references = []
    files = staged_files(stage)
    for path in files:
        data = path.read_bytes()
        rel = path.relative_to(stage).as_posix()
        if posixpath.isabs(rel) or ".." in rel.split("/"):
            raise DeployError(f"unsafe deployment path: {rel}")
        digest = hashlib.sha1(data).hexdigest()
        size = len(data)
        api.upload_file(data, rel, digest, size)
        references.append({"file": rel, "sha": digest, "size": size})

    payload = {
        "name": project_name,
        "project": project_id,
        "files": references,
        "meta": {"deploymentTool": "dutiva-vercel-deploy-py1"},
    }
    if production:
        payload["target"] = "production"
    created = api.create_deployment(payload)
    current = created
    deployment_id = str(created["id"])
    url = str(created.get("url") or "")
    deadline = time.monotonic() + timeout
    state = deployment_state(created)
    while state not in TERMINAL_SUCCESS | TERMINAL_FAILURES:
        if time.monotonic() >= deadline:
            raise DeployError(f"deployment {deployment_id} did not reach a terminal state within {timeout}s")
        time.sleep(poll_interval)
        current = api.deployment(deployment_id)
        state = deployment_state(current)
        url = str(current.get("url") or url)
    if state in TERMINAL_FAILURES:
        detail = current.get("errorMessage") or current.get("errorCode") or state
        raise DeployError(f"deployment {deployment_id} failed: {scrub(detail, token)}")
    if not url:
        raise DeployError(f"deployment {deployment_id} is READY but returned no URL")
    return deployment_id, url if url.startswith("http") else f"https://{url}"


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description="deploy an assembled Vercel project without the Vercel CLI")
    parser.add_argument("stage", type=Path)
    parser.add_argument("--prod", action="store_true")
    parser.add_argument("--timeout", type=int, default=900)
    parser.add_argument("--api-base", default=os.environ.get("VERCEL_API_BASE", "https://api.vercel.com"))
    args = parser.parse_args(argv)
    token = os.environ.get("VERCEL_TOKEN", "")
    if not token:
        print("vercel_deploy: VERCEL_TOKEN is required", file=sys.stderr)
        return 64
    try:
        deployment_id, url = deploy(args.stage, args.prod, token, args.api_base, args.timeout)
    except DeployError as exc:
        print(f"vercel_deploy: {scrub(exc, token)}", file=sys.stderr)
        return 1
    print(f"vercel_deploy: {deployment_id} READY at {url}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
