#!/usr/bin/env python3
"""Memory change-sequence paging evidence through real PostgREST.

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
import re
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
MIGRATIONS = ROOT / "backends/wellness/supabase/migrations"
TESTS = ROOT / "backends/wellness/supabase/tests"
POSTGRES_IMAGE = "postgres:18"
POSTGREST_IMAGE = "postgrest/postgrest:v14.1"
JWT_SECRET = secrets.token_urlsafe(48)
USER_ID = "00000000-0000-4000-8000-0000000000c2"
EMAIL = "memory-paging@test.dev"
ROWS = 503
CAP = 400
TARGET_INDEX = ROWS - 1
TARGET = f"aaaaaaaa-0000-4000-8000-{TARGET_INDEX:012x}"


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


def local_rewrite(body: str) -> str:
    body = re.sub(
        r"create extension if not exists (vector|pg_cron|pg_net)\s*;",
        r"-- \g<0>",
        body,
        flags=re.IGNORECASE,
    )
    body = re.sub(r"\bvector\s*\(\s*\d+\s*\)", "float8[]", body)
    body = re.sub(r"::\s*vector\b", "::float8[]", body)
    body = re.sub(
        r"using hnsw \((\w+) vector_cosine_ops\)",
        r"using gin (\1)",
        body,
        flags=re.IGNORECASE,
    )
    return re.sub(r"\bvector\b", "float8[]", body)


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


def rpc(port: int, token: str, function: str, payload: dict):
    body = json.dumps(payload, separators=(",", ":")).encode()
    request = urllib.request.Request(
        f"http://127.0.0.1:{port}/rpc/{function}",
        data=body,
        method="POST",
        headers={
            "authorization": f"Bearer {token}",
            "content-type": "application/json",
        },
    )
    try:
        with urllib.request.urlopen(request, timeout=10) as response:
            return response.status, json.loads(response.read().decode())
    except urllib.error.HTTPError as error:
        raw = error.read().decode()
        try:
            return error.code, json.loads(raw)
        except json.JSONDecodeError:
            return error.code, {"raw": raw}


def wait_for_postgrest(port: int):
    deadline = time.time() + 30
    while time.time() < deadline:
        try:
            with urllib.request.urlopen(f"http://127.0.0.1:{port}/", timeout=1) as response:
                response.read()
                return
        except (urllib.error.URLError, TimeoutError, ConnectionError):
            time.sleep(0.2)
    raise RuntimeError("PostgREST did not become ready")


class CoreGateway(http.server.BaseHTTPRequestHandler):
    """Supabase-shaped auth/rest loopback adapter in front of bare PostgREST."""

    postgrest_port = 0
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
            "access_token": jwt(USER_ID, now + 3600, EMAIL),
            "refresh_token": "fixture-refresh",
            "token_type": "bearer",
            "expires_in": 3600,
            "user": {"id": USER_ID, "email": EMAIL},
        }

    def handle_auth(self) -> bool:
        def request_body() -> bytes:
            length = int(self.headers.get("content-length") or 0)
            return self.rfile.read(length) if length else b"{}"

        if self.path.startswith("/auth/v1/verify") and self.command == "POST":
            try:
                payload = json.loads(request_body())
            except json.JSONDecodeError:
                payload = {}
            if payload.get("email") != EMAIL or payload.get("token") != "123456":
                self.answer_json(400, {"code": "otp_invalid", "message": "invalid code"})
            else:
                self.answer_json(200, self.session_payload())
            return True
        if self.path.startswith("/auth/v1/token") and self.command == "POST":
            try:
                payload = json.loads(request_body())
            except json.JSONDecodeError:
                payload = {}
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
        if self.path.startswith("/functions/v1/portal-embed") and self.command == "POST":
            length = int(self.headers.get("content-length") or 0)
            if length:
                self.rfile.read(length)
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
        try:
            if raw:
                self.wfile.write(raw)
        except BrokenPipeError:
            pass


def insert_fixture_rows(pg_port: int):
    psql(pg_port, "-c", f"""
insert into auth.users (id, email, email_confirmed_at, raw_user_meta_data) values
  ('{USER_ID}', '{EMAIL}', now(),
   '{{"adult_declared":true,"adult_declaration_version":"2026-12-10"}}'::jsonb);
""")
    rows = []
    for index in range(ROWS):
        memory_id = f"aaaaaaaa-0000-4000-8000-{index:012x}"
        rows.append(
            f"('{memory_id}', '{USER_ID}', 'fact', 'Memory {index}', 'model_proposed', '[]'::jsonb, "
            f"'2026-01-01T00:00:00Z', '2026-01-01T00:00:00Z', 0, {index + 1})"
        )
    for start in range(0, len(rows), 100):
        psql(pg_port, "-c",
            "insert into public.portal_memory_items "
            "(id, user_id, kind, text, source, provenance, created_at, updated_at, consent_revision, change_seq) values\n"
            + ",\n".join(rows[start:start + 100])
            + ";")


def run_core_example(gateway_port: int):
    with tempfile.TemporaryDirectory(prefix="memory-paging-probe-") as core_dir:
        probe = run([
            "cargo", "run", "-q", "--manifest-path", ROOT / "Cargo.toml",
            "-p", "dutiva-core", "--example", "wellness-memory-paging-probe",
            "--features", "wellness", "--",
            Path(core_dir) / "core.db", f"http://127.0.0.1:{gateway_port}", EMAIL, TARGET,
        ])
    lines = [line for line in probe.stdout.splitlines() if line.strip()]
    try:
        return json.loads(lines[-1])
    except (IndexError, json.JSONDecodeError) as error:
        raise RuntimeError(f"memory paging probe gave no result object\n{probe.stdout}") from error


def main() -> int:
    for executable in ("docker", "psql", "cargo"):
        if not shutil.which(executable):
            raise RuntimeError(f"{executable} is required")
    suffix = f"{os.getpid()}-{int(time.time())}"
    pg_name = f"memory-paging-pg-{suffix}"
    rest_name = f"memory-paging-rest-{suffix}"
    pg_port = free_port()
    rest_port = free_port()
    docker(
        "run", "--rm", "-d", "--name", pg_name,
        "-e", "POSTGRES_PASSWORD=postgres",
        "-p", f"127.0.0.1:{pg_port}:5432",
        POSTGRES_IMAGE,
    )
    gateway = None
    try:
        env = os.environ.copy()
        env["PGPASSWORD"] = "postgres"
        subprocess.run(
            ["bash", str(ROOT / "tool" / "wait_postgres.sh"), "127.0.0.1", str(pg_port), "postgres", "postgres"],
            check=True,
            env=env,
        )
        print("replaying Wellness migration history", flush=True)
        psql(pg_port, "-f", TESTS / "local_shims.sql")
        with tempfile.TemporaryDirectory(prefix="memory-postgrest-sql-") as rewritten:
            rewrite_dir = Path(rewritten)
            for migration in sorted(MIGRATIONS.glob("*.sql")):
                target = rewrite_dir / migration.name
                target.write_text(local_rewrite(migration.read_text()), encoding="utf-8")
                psql(pg_port, "-f", target)
        print("Wellness migration replay passed", flush=True)
        insert_fixture_rows(pg_port)
        rest_password = secrets.token_urlsafe(18)
        psql(pg_port, "-c", "\n".join([
            f"create role authenticator login password '{rest_password}' noinherit;",
            "grant anon, authenticated to authenticator;",
        ]))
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
            status, rows = rpc(rest_port, token, "portal_memory_v2_changes", {"since_seq": 0, "page": 500})
            direct = {
                "status": status,
                "rows": len(rows) if isinstance(rows, list) else None,
                "target_present": isinstance(rows, list) and any(row.get("id") == TARGET for row in rows),
            }
            if status != 200 or direct["rows"] != CAP or direct["target_present"]:
                raise RuntimeError(f"direct capped memory fixture invalid: {direct!r}")
            print(f"memory direct capped fixture: {json.dumps(direct, sort_keys=True)}")

            CoreGateway.postgrest_port = rest_port
            gateway_port = free_port()
            gateway = http.server.ThreadingHTTPServer(("127.0.0.1", gateway_port), CoreGateway)
            thread = threading.Thread(target=gateway.serve_forever, daemon=True)
            thread.start()
            core = run_core_example(gateway_port)
            print(f"memory core paging probe: {json.dumps(core, sort_keys=True)}")
            expected = {"memory_rows": ROWS, "target_present": True}
            if core != expected:
                print(f"memory paging boundary failure: {core!r}")
                return 1
            print("memory paging probe passed")
            return 0
        finally:
            if gateway is not None:
                gateway.shutdown()
                gateway.server_close()
            docker("rm", "-f", rest_name, check=False)
    finally:
        docker("rm", "-f", pg_name, check=False)


if __name__ == "__main__":
    raise SystemExit(main())
