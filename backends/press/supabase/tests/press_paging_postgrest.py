#!/usr/bin/env python3
"""Press desk paging evidence through real PostgREST.

The PostgreSQL and PostgREST containers are disposable loopback-only fixtures.
They prove the authenticated transport path; they are not a Supabase project,
production deployment, production migration or member-data test.
"""
from __future__ import annotations

import base64
import hashlib
import hmac
import http.server
import json
import os
from pathlib import Path
import secrets
import shutil
import socket
import subprocess
import tempfile
import threading
import time
import urllib.error
import urllib.request

ROOT = Path(__file__).resolve().parents[4]
MIGRATIONS = ROOT / "backends/press/supabase/migrations"
TESTS = ROOT / "backends/press/supabase/tests"
POSTGRES_IMAGE = "postgres:18"
POSTGREST_IMAGE = "postgrest/postgrest:v14.1"
JWT_SECRET = secrets.token_urlsafe(48)
USER_ID = "68686868-6868-4868-8868-686868686868"
EMAIL = "press-paging@test.dev"
ORG_ID = "56565656-5656-4565-8656-565656565656"
ROWS = 1001
CAP = 500
TARGET = "00000000-0000-4000-8000-000000001000"
INVITATION_ROWS = 501
INVITATION_TARGET = f"00000000-0000-4000-8000-{500:012x}"
SUGGESTION_ROWS = 201
SUGGESTION_TARGET = "00000000-0000-4000-8000-000000000001"


def free_port() -> int:
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


def run(args, *, env=None, check=True):
    result = subprocess.run(
        [str(arg) for arg in args],
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        env=env,
    )
    if check and result.returncode != 0:
        raise RuntimeError(f"{' '.join(map(str, args))} failed\n{result.stdout}")
    return result


def docker(*args, check=True):
    return run(["docker", *args], check=check)


def psql(port: int, *args):
    env = os.environ.copy()
    env["PGPASSWORD"] = "postgres"
    return run([
        "psql", "-h", "127.0.0.1", "-p", str(port), "-U", "postgres",
        "-v", "ON_ERROR_STOP=1", *args,
    ], env=env)


def jwt(sub: str, expires_at: int, email: str = EMAIL) -> str:
    def part(value) -> str:
        raw = json.dumps(value, separators=(",", ":")).encode()
        return base64.urlsafe_b64encode(raw).decode().rstrip("=")

    header = part({"alg": "HS256", "typ": "JWT"})
    claims = part({
        "iss": "supabase-demo",
        "role": "authenticated",
        "sub": sub,
        "email": email,
        "iat": expires_at - 7200,
        "exp": expires_at,
    })
    signed = f"{header}.{claims}".encode()
    signature = base64.urlsafe_b64encode(
        hmac.new(JWT_SECRET.encode(), signed, hashlib.sha256).digest()
    ).decode().rstrip("=")
    return f"{header}.{claims}.{signature}"


def request(port: int, token: str, method: str, path: str, payload=None):
    body = None if payload is None else json.dumps(payload, separators=(",", ":")).encode()
    req = urllib.request.Request(
        f"http://127.0.0.1:{port}/{path}",
        data=body,
        method=method,
        headers={
            "content-type": "application/json",
            "authorization": f"Bearer {token}",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=20) as response:
            raw = response.read()
            return response.status, json.loads(raw) if raw else None
    except urllib.error.HTTPError as error:
        raw = error.read()
        try:
            parsed = json.loads(raw)
        except json.JSONDecodeError:
            parsed = {"raw": raw.decode("utf-8", "replace")}
        return error.code, parsed


def wait_for_postgrest(port: int):
    deadline = time.time() + 20
    while time.time() < deadline:
        try:
            with urllib.request.urlopen(f"http://127.0.0.1:{port}/", timeout=1) as response:
                response.read()
                return
        except Exception:
            time.sleep(0.2)
    raise RuntimeError("PostgREST did not become ready")


class CoreGateway(http.server.BaseHTTPRequestHandler):
    """Supabase-shaped loopback gateway in front of bare PostgREST."""

    postgrest_port = 0
    server_version = "DutivaPressFixture/1"
    protocol_version = "HTTP/1.1"

    def log_message(self, _format, *args):
        return

    def do_GET(self):
        self.handle_any()

    def do_POST(self):
        self.handle_any()

    def do_PATCH(self):
        self.handle_any()

    def do_DELETE(self):
        self.handle_any()

    def answer_json(self, status: int, value):
        raw = json.dumps(value, separators=(",", ":")).encode()
        self.send_response(status)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def session_payload(self):
        now = int(time.time())
        return {
            "access_token": jwt(USER_ID, now + 3600),
            "refresh_token": "fixture-refresh",
            "token_type": "bearer",
            "expires_in": 3600,
            "user": {"id": USER_ID, "email": EMAIL},
        }

    def request_body(self) -> dict:
        length = int(self.headers.get("content-length") or 0)
        raw = self.rfile.read(length) if length else b"{}"
        try:
            return json.loads(raw)
        except json.JSONDecodeError:
            return {}

    def handle_auth(self) -> bool:
        if self.path.startswith("/auth/v1/verify") and self.command == "POST":
            payload = self.request_body()
            if payload.get("email") != EMAIL or payload.get("token") != "123456":
                self.answer_json(400, {"code": "otp_invalid", "message": "invalid code"})
            else:
                self.answer_json(200, self.session_payload())
            return True
        if self.path.startswith("/auth/v1/token") and self.command == "POST":
            payload = self.request_body()
            if payload.get("refresh_token") != "fixture-refresh":
                self.answer_json(400, {"code": "refresh_token_not_found", "message": "missing refresh token"})
            else:
                self.answer_json(200, self.session_payload())
            return True
        if self.path.startswith("/auth/v1/user") and self.command == "GET":
            if not self.headers.get("authorization", "").startswith("Bearer "):
                self.answer_json(401, {"code": "no_authorization", "message": "missing bearer token"})
            else:
                self.answer_json(200, {"id": USER_ID, "email": EMAIL})
            return True
        if self.path.startswith("/auth/v1/otp") and self.command == "POST":
            self.answer_json(200, {})
            return True
        return False

    def handle_any(self):
        if self.handle_auth():
            return
        if self.path.startswith("/functions/v1/press-ai") and self.command == "POST":
            payload = self.request_body()
            kind = payload.get("kind")
            if kind == "chat_threads":
                self.answer_json(200, {"threads": []})
            elif kind == "chat_history":
                self.answer_json(200, {"turns": []})
            else:
                self.answer_json(200, {})
            return
        prefix = "/rest/v1"
        if not self.path.startswith(prefix + "/"):
            self.answer_json(404, {"message": "not found"})
            return
        length = int(self.headers.get("content-length") or 0)
        body = self.rfile.read(length) if length else None
        target_path = self.path[len(prefix):]
        headers = {}
        for name in ("authorization", "content-type", "accept", "prefer"):
            value = self.headers.get(name)
            if value:
                headers[name] = value
        upstream = urllib.request.Request(
            f"http://127.0.0.1:{self.postgrest_port}{target_path}",
            data=body,
            method=self.command,
            headers=headers,
        )
        try:
            with urllib.request.urlopen(upstream, timeout=20) as response:
                raw = response.read()
                status = response.status
        except urllib.error.HTTPError as error:
            raw = error.read()
            status = error.code
        except OSError as error:
            self.answer_json(502, {"message": f"fixture upstream failure: {error}"})
            return
        self.send_response(status)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)


def insert_mentions(pg_port: int):
    values = []
    for index in range(ROWS):
        row_id = f"00000000-0000-4000-8000-{index:012d}"
        values.append(
            f"('{row_id}', '{ORG_ID}', '{USER_ID}', 'Fixture', 'Mention {index}', '', 'neutral')"
        )
    for start in range(0, len(values), 100):
        psql(
            pg_port,
            "-c",
            "insert into public.press_mentions (id, org_id, created_by, source, title, url, sentiment) values "
            + ",".join(values[start:start + 100]),
        )
    invitations = []
    for index in range(INVITATION_ROWS):
        row_id = f"00000000-0000-4000-8000-{index:012x}"
        invitations.append(
            f"('{row_id}', '{ORG_ID}', 'invitee-{index}@test.dev', 'member', '{USER_ID}', "
            f"'2026-12-19T00:{index // 60:02}:{index % 60:02}+00')"
        )
    for start in range(0, len(invitations), 100):
        psql(
            pg_port,
            "-c",
            "insert into public.press_invitations (id, org_id, email, role, invited_by, created_at) values "
            + ",".join(invitations[start:start + 100]),
        )

    suggestions = []
    for index in range(SUGGESTION_ROWS):
        row_id = f"00000000-0000-4000-8000-{index + 1:012x}"
        created = f"2026-12-19T00:{index // 60:02}:{index % 60:02}+00"
        suggestions.append(
            f"('{row_id}', '{ORG_ID}', 'memory', 'Suggestion {index}', 'Suggestion {index}', "
            f"'{{}}'::jsonb, 'model', 'pending', null, '{created}')"
        )
    for start in range(0, len(suggestions), 100):
        psql(
            pg_port,
            "-c",
            "insert into public.press_suggestions (id, org_id, kind, title_en, title_fr, payload, source, status, dedupe_key, created_at) values "
            + ",".join(suggestions[start:start + 100]),
        )


def main():
    if not shutil.which("docker"):
        raise RuntimeError("docker is required for the disposable PostgreSQL/PostgREST containers")
    if not shutil.which("psql"):
        raise RuntimeError("psql is required for the disposable PostgreSQL fixture")
    if not shutil.which("cargo"):
        raise RuntimeError("cargo is required for the real Press core probe")

    suffix = f"{os.getpid()}-{int(time.time())}"
    pg_name = f"press-paging-pg-{suffix}"
    rest_name = f"press-paging-rest-{suffix}"
    pg_port = free_port()
    rest_port = free_port()
    docker(
        "run", "--rm", "-d", "--name", pg_name,
        "-e", "POSTGRES_PASSWORD=postgres",
        "-p", f"127.0.0.1:{pg_port}:5432",
        POSTGRES_IMAGE,
    )
    try:
        env = os.environ.copy()
        env["PGPASSWORD"] = "postgres"
        subprocess.run(
            ["bash", str(ROOT / "tool" / "wait_postgres.sh"), "127.0.0.1", str(pg_port), "postgres", "postgres"],
            check=True,
            env=env,
        )
        psql(pg_port, "-f", TESTS / "local_shims.sql")
        for migration in sorted(MIGRATIONS.glob("*.sql")):
            psql(pg_port, "-f", migration)
        rest_password = secrets.token_urlsafe(18)
        psql(pg_port, "-c", "\n".join([
            f"create role authenticator login password '{rest_password}' noinherit;",
            "grant anon, authenticated to authenticator;",
            f"insert into auth.users (id, email, email_confirmed_at) values ('{USER_ID}', '{EMAIL}', now());",
            f"insert into public.press_orgs (id, name, slug, created_by) values ('{ORG_ID}', 'Fixture Desk', 'fixture-desk', '{USER_ID}');",
            f"insert into public.press_access (org_id, user_id, role, granted_by) values ('{ORG_ID}', '{USER_ID}', 'owner', '{USER_ID}');",
        ]))
        insert_mentions(pg_port)

        rest_uri = f"postgresql://authenticator:{rest_password}@127.0.0.1:{pg_port}/postgres"
        docker(
            "run", "--rm", "-d", "--name", rest_name, "--network", "host",
            "-e", f"PGRST_DB_URI={rest_uri}",
            "-e", "PGRST_DB_SCHEMAS=public",
            "-e", "PGRST_DB_ANON_ROLE=anon",
            "-e", f"PGRST_JWT_SECRET={JWT_SECRET}",
            "-e", f"PGRST_SERVER_PORT={rest_port}",
            "-e", f"PGRST_DB_MAX_ROWS={CAP}",
            POSTGREST_IMAGE,
        )
        try:
            wait_for_postgrest(rest_port)
            token = jwt(USER_ID, int(time.time()) + 3600)
            status, direct = request(
                rest_port,
                token,
                "GET",
                f"press_mentions?select=*&org_id=eq.{ORG_ID}&order=id.asc&limit=1000",
            )
            direct_rows = len(direct) if isinstance(direct, list) else -1
            direct_target = isinstance(direct, list) and any(row.get("id") == TARGET for row in direct)
            print(json.dumps({
                "direct_status": status,
                "direct_rows": direct_rows,
                "direct_target_present": direct_target,
            }, sort_keys=True))
            if status != 200 or direct_rows != CAP or direct_target:
                raise RuntimeError("direct capped PostgREST boundary did not hold")
            status, invitation_rows = request(
                rest_port,
                token,
                "GET",
                f"press_invitations?select=id,email,role,created_at&org_id=eq.{ORG_ID}&claimed_at=is.null&order=id.asc&limit=500",
            )
            direct_invitations = {
                "status": status,
                "rows": len(invitation_rows) if isinstance(invitation_rows, list) else None,
                "target_present": isinstance(invitation_rows, list) and any(
                    row.get("id") == INVITATION_TARGET for row in invitation_rows
                ),
            }
            print(f"press direct capped invitations: {json.dumps(direct_invitations, sort_keys=True)}")
            if status != 200 or direct_invitations["rows"] != CAP or direct_invitations["target_present"]:
                raise RuntimeError(f"direct capped invitation boundary did not hold: {direct_invitations!r}")
            status, suggestion_rows = request(
                rest_port,
                token,
                "GET",
                f"press_suggestions?select=*&org_id=eq.{ORG_ID}&status=eq.pending&order=created_at.desc,id.desc&limit=200",
            )
            direct_suggestions = {
                "status": status,
                "rows": len(suggestion_rows) if isinstance(suggestion_rows, list) else None,
                "target_present": isinstance(suggestion_rows, list) and any(
                    row.get("id") == SUGGESTION_TARGET for row in suggestion_rows
                ),
            }
            print(f"press direct limited suggestions: {json.dumps(direct_suggestions, sort_keys=True)}")
            if status != 200 or direct_suggestions["rows"] != 200 or direct_suggestions["target_present"]:
                raise RuntimeError(f"direct limited suggestion boundary did not hold: {direct_suggestions!r}")

            gateway_port = free_port()
            CoreGateway.postgrest_port = rest_port
            gateway = http.server.ThreadingHTTPServer(("127.0.0.1", gateway_port), CoreGateway)
            thread = threading.Thread(target=gateway.serve_forever, daemon=True)
            thread.start()
            try:
                with tempfile.TemporaryDirectory(prefix="press-core-probe-") as core_dir:
                    probe = run([
                        "cargo", "run", "-q", "--manifest-path", ROOT / "Cargo.toml",
                        "-p", "dutiva-core", "--example", "press-paging-probe",
                        "--features", "press", "--",
                        Path(core_dir) / "press.db", f"http://127.0.0.1:{gateway_port}", EMAIL, TARGET,
                        INVITATION_TARGET,
                        SUGGESTION_TARGET,
                    ])
                lines = [line for line in probe.stdout.splitlines() if line.strip()]
                result = json.loads(lines[-1])
                print(f"press paging core: {json.dumps(result, sort_keys=True)}")
                expected = {
                    "mention_rows": ROWS,
                    "target_present": True,
                    "invitation_rows": INVITATION_ROWS,
                    "invitation_target_present": True,
                    "suggestion_rows": SUGGESTION_ROWS,
                    "suggestion_target_present": True,
                }
                if result != expected:
                    raise RuntimeError(f"press paging boundary failure: {result!r} != {expected!r}")
            finally:
                gateway.shutdown()
                gateway.server_close()
        finally:
            docker("rm", "-f", rest_name, check=False)
    finally:
        docker("rm", "-f", pg_name, check=False)


if __name__ == "__main__":
    main()
