#!/usr/bin/env python3
"""Ops capped-read paging evidence through real PostgREST.

The PostgreSQL and PostgREST containers are disposable loopback-only synthetic
fixtures. They are not a Supabase project, production deployment, production
migration or member-data test.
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
POSTGRES_IMAGE = "postgres:18"
POSTGREST_IMAGE = "postgrest/postgrest:v14.1"
JWT_SECRET = secrets.token_urlsafe(48)
USER_ID = "69696969-6969-4696-8969-696969696969"
EMAIL = "ops-paging@test.dev"
ORG_ID = "57575757-5757-4575-8757-575757575757"
MEMBER_ID = "58585858-5858-4585-8585-585858585858"
ROWS = 1001
CAP = 500
TARGET = f"00000000-0000-4000-8000-{1000:012x}"
INVITATION_ROWS = 501
INVITATION_TARGET = f"00000000-0000-4000-8000-{500:012x}"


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
        raise RuntimeError(f"{' '.join(map(str, args))} failed\n{result.stdout[-12000:]}")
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
        with urllib.request.urlopen(req, timeout=30) as response:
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
    deadline = time.time() + 30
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
    organization_reads = []
    server_version = "DutivaOpsFixture/1"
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
        prefix = "/rest/v1"
        if not self.path.startswith(prefix + "/"):
            self.answer_json(404, {"message": "not found"})
            return
        length = int(self.headers.get("content-length") or 0)
        body = self.rfile.read(length) if length else None
        target_path = self.path[len(prefix):]
        if target_path.startswith("/organizations?"):
            type(self).organization_reads.append(target_path)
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
            with urllib.request.urlopen(upstream, timeout=30) as response:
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



def insert_fixture_rows(pg_port: int):
    seed = [
        f"insert into auth.users (id, email) values ('{USER_ID}', '{EMAIL}');",
        f"insert into public.organizations (id, name, created_by) values ('{ORG_ID}', 'AAA Fixture Ops', '{USER_ID}');",
        "insert into public.organization_members (id, organization_id, user_id, role) values "
        f"('{MEMBER_ID}', '{ORG_ID}', '{USER_ID}', 'owner');",
    ]
    notifications = []
    for index in range(ROWS):
        row_id = f"00000000-0000-4000-8000-{index:012x}"
        notifications.append(
            f"('{row_id}', '{ORG_ID}', '{MEMBER_ID}', 'task_due', 'Task {index}', 'Tâche {index}', "
            "'', '', '/work')"
        )
    for start in range(0, len(notifications), 100):
        seed.append(
            "insert into public.notifications (id, organization_id, member_id, kind, title_en, title_fr, body_en, body_fr, route_link) values\n"
            + ",\n".join(notifications[start:start + 100])
            + ";"
        )
    ceiling_organizations = []
    ceiling_members = []
    for index in range(1000):
        org_id = f"10000000-0000-4000-8000-{index:012x}"
        member_id = f"20000000-0000-4000-8000-{index:012x}"
        ceiling_organizations.append(
            f"('{org_id}', 'Ceiling Fixture {index:04}', '{USER_ID}')"
        )
        ceiling_members.append(
            f"('{member_id}', '{org_id}', '{USER_ID}', 'owner')"
        )
    for start in range(0, len(ceiling_organizations), 100):
        seed.append(
            "insert into public.organizations (id, name, created_by) values\n"
            + ",\n".join(ceiling_organizations[start:start + 100])
            + ";"
        )
        seed.append(
            "insert into public.organization_members (id, organization_id, user_id, role) values\n"
            + ",\n".join(ceiling_members[start:start + 100])
            + ";"
        )

    invitations = []
    for index in range(INVITATION_ROWS):
        row_id = f"00000000-0000-4000-8000-{index:012x}"
        invitations.append(
            f"('{row_id}', '{ORG_ID}', 'invitee-{index}@test.dev', 'member', '{{}}', '{USER_ID}', "
            f"'2026-12-19T00:{index // 60:02}:{index % 60:02}+00')"
        )
    for start in range(0, len(invitations), 100):
        seed.append(
            "insert into public.org_invites (id, organization_id, email, role, granted_modules, invited_by, created_at) values\n"
            + ",\n".join(invitations[start:start + 100])
            + ";"
        )
    for statement in seed:
        psql(pg_port, "-c", statement)


def run_core_example(gateway_port: int):
    with tempfile.TemporaryDirectory(prefix="ops-paging-probe-") as core_dir:
        probe = run([
            "cargo", "run", "-q", "--manifest-path", ROOT / "Cargo.toml",
            "-p", "dutiva-core", "--example", "ops-paging-probe",
            "--features", "ops", "--",
            Path(core_dir) / "core.db", f"http://127.0.0.1:{gateway_port}", EMAIL, TARGET,
            INVITATION_TARGET,
        ])
    lines = [line for line in probe.stdout.splitlines() if line.strip()]
    try:
        return json.loads(lines[-1])
    except (IndexError, json.JSONDecodeError) as error:
        raise RuntimeError(f"ops paging probe gave no result object\n{probe.stdout}") from error


def main() -> int:
    for executable in ("docker", "psql", "cargo"):
        if not shutil.which(executable):
            raise RuntimeError(f"{executable} is required")
    suffix = f"{os.getpid()}-{int(time.time())}"
    pg_name = f"ops-paging-pg-{suffix}"
    rest_name = f"ops-paging-rest-{suffix}"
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
        print("replaying Ops migration history", flush=True)
        psql(pg_port, "-f", ROOT / "backends/ops/supabase/tests/local_shims.sql")
        for migration in sorted((ROOT / "backends/ops/supabase/migrations").glob("*.sql")):
            psql(pg_port, "-f", migration)
        print("Ops migration replay passed", flush=True)
        rest_password = secrets.token_urlsafe(18)
        psql(pg_port, "-c", "\n".join([
            f"create role authenticator login password '{rest_password}' noinherit;",
            "grant anon, authenticated to authenticator;",
        ]))
        insert_fixture_rows(pg_port)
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
            status, rows = request(
                rest_port,
                token,
                "GET",
                f"notifications?select=*&organization_id=eq.{ORG_ID}&order=id.asc&limit=1000",
            )
            direct = {
                "status": status,
                "rows": len(rows) if isinstance(rows, list) else None,
                "target_present": isinstance(rows, list) and any(row.get("id") == TARGET for row in rows),
            }
            if status != 200 or direct["rows"] != CAP or direct["target_present"]:
                raise RuntimeError(f"direct capped notifications fixture invalid: {direct!r}")
            print(f"ops direct capped fixture: {json.dumps(direct, sort_keys=True)}")
            status, invitation_rows = request(
                rest_port,
                token,
                "GET",
                f"org_invites?select=id,email,role,granted_modules,access_expires_at,expires_at,created_at&organization_id=eq.{ORG_ID}&accepted_at=is.null&order=id.asc&limit=500",
            )
            direct_invitations = {
                "status": status,
                "rows": len(invitation_rows) if isinstance(invitation_rows, list) else None,
                "target_present": isinstance(invitation_rows, list) and any(
                    row.get("id") == INVITATION_TARGET for row in invitation_rows
                ),
            }
            print(f"ops direct capped invitations: {json.dumps(direct_invitations, sort_keys=True)}")
            if status != 200 or direct_invitations["rows"] != CAP or direct_invitations["target_present"]:
                raise RuntimeError(f"direct capped invitation fixture invalid: {direct_invitations!r}")

            gateway_port = free_port()
            CoreGateway.postgrest_port = rest_port
            gateway = http.server.ThreadingHTTPServer(("127.0.0.1", gateway_port), CoreGateway)
            thread = threading.Thread(target=gateway.serve_forever, daemon=True)
            thread.start()
            core = run_core_example(gateway_port)
            print(f"ops core paging probe: {json.dumps(core, sort_keys=True)}")
            expected = {
                "notification_rows": ROWS,
                "target_present": True,
                "invitation_rows": INVITATION_ROWS,
                "invitation_target_present": True,
                "membership_rows": 1001,
                "missing_ceilings": 0,
            }
            organization_reads = len(CoreGateway.organization_reads)
            print(f"ops organization ceiling dependent reads: {organization_reads}")
            if core != expected or organization_reads != 0:
                print(f"ops paging boundary failure: {core!r}")
                return 1
            print("ops paging probe passed")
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
