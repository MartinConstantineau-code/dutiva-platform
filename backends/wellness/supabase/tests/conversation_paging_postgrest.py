#!/usr/bin/env python3
"""Mira and private-note backward paging evidence through real PostgREST.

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
OTHER_USER_ID = "00000000-0000-4000-8000-0000000000c3"
EMAIL = "conversation-paging@test.dev"
MIRA_ROWS = 51
MIRA_CAP = 40
MIRA_TARGET_INDEX = 1
MIRA_TARGET = f"bbbbbbbb-0000-4000-8000-{MIRA_TARGET_INDEX:012x}"
MIRA_OLDEST = "bbbbbbbb-0000-4000-8000-000000000000"
MIRA_THREAD = "cccccccc-0000-4000-8000-0000000000a1"
NOTE_ROWS = 151
NOTE_CAP = 40
NOTE_TARGET_INDEX = 1
NOTE_TARGET = f"dddddddd-0000-4000-8000-{NOTE_TARGET_INDEX:012x}"
NOTE_OLDEST = "dddddddd-0000-4000-8000-000000000000"
NOTE_THREAD = "eeeeeeee-0000-4000-8000-0000000000a2"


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
   '{{"adult_declared":true,"adult_declaration_version":"2026-12-10"}}'::jsonb),
  ('{OTHER_USER_ID}', 'other-conversation@test.dev', now(),
   '{{"adult_declared":true,"adult_declaration_version":"2026-12-10"}}'::jsonb);
insert into public.portal_chat_threads (id, user_id, title) values
  ('{MIRA_THREAD}', '{USER_ID}', 'conversation');
insert into public.community_note_threads (id, member_a, member_b, handle_a, handle_b) values
  ('{NOTE_THREAD}', '{USER_ID}', '{OTHER_USER_ID}', 'mine', 'sam');
""")
    mira_rows = []
    for index in range(MIRA_ROWS):
        row_id = f"bbbbbbbb-0000-4000-8000-{index:012x}"
        # Pairs share a timestamp so a backward page split must carry the id tie-breaker.
        minute_pair = index // 2
        timestamp = f"2026-12-20T{minute_pair // 60:02d}:{minute_pair % 60:02d}:00Z"
        role = "member" if index % 2 == 0 else "mira"
        mira_rows.append(
            f"('{row_id}', '{MIRA_THREAD}', '{USER_ID}', '{role}', 'Mira message {index}', "
            f"'{{}}'::jsonb, '{timestamp}')"
        )
    psql(pg_port, "-c",
        "insert into public.portal_chat_messages "
        "(id, thread_id, user_id, role, content, meta, created_at) values\n"
        + ",\n".join(mira_rows)
        + ";")
    note_rows = []
    for index in range(NOTE_ROWS):
        row_id = f"dddddddd-0000-4000-8000-{index:012x}"
        minute_pair = index // 2
        timestamp = f"2026-12-20T{minute_pair // 60:02d}:{minute_pair % 60:02d}:00Z"
        author = USER_ID if index % 2 == 0 else OTHER_USER_ID
        handle = "mine" if index % 2 == 0 else "sam"
        note_rows.append(
            f"('{row_id}', '{NOTE_THREAD}', '{author}', '{handle}', 'Note {index}', 'en', 'published', "
            f"'{timestamp}')"
        )
    for start in range(0, len(note_rows), 100):
        psql(pg_port, "-c",
            "insert into public.community_note_messages "
            "(id, thread_id, author_id, handle_text, body, lang, status, created_at) values\n"
            + ",\n".join(note_rows[start:start + 100])
            + ";")


def rest_rows(port: int, token: str, path: str):
    request = urllib.request.Request(
        f"http://127.0.0.1:{port}{path}",
        headers={"authorization": f"Bearer {token}"},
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


def run_core_example(gateway_port: int):
    with tempfile.TemporaryDirectory(prefix="conversation-paging-probe-") as core_dir:
        probe = run([
            "cargo", "run", "-q", "--manifest-path", ROOT / "Cargo.toml",
            "-p", "dutiva-core", "--example", "wellness-conversation-paging-probe",
            "--features", "wellness", "--",
            Path(core_dir) / "core.db", f"http://127.0.0.1:{gateway_port}", EMAIL,
            jwt(USER_ID, int(time.time()) + 3600),
            MIRA_THREAD, MIRA_TARGET, MIRA_OLDEST, NOTE_THREAD, NOTE_TARGET, NOTE_OLDEST,
        ])
    lines = [line for line in probe.stdout.splitlines() if line.strip()]
    try:
        return json.loads(lines[-1])
    except (IndexError, json.JSONDecodeError) as error:
        raise RuntimeError(f"conversation paging probe gave no result object\n{probe.stdout}") from error


def main() -> int:
    for executable in ("docker", "psql", "cargo"):
        if not shutil.which(executable):
            raise RuntimeError(f"{executable} is required")
    suffix = f"{os.getpid()}-{int(time.time())}"
    pg_name = f"conversation-paging-pg-{suffix}"
    rest_name = f"conversation-paging-rest-{suffix}"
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
            "grant select on public.portal_chat_messages to authenticated;",
            "grant select on public.community_note_messages to authenticated;",
        ]))
        rest_uri = f"postgresql://authenticator:{rest_password}@127.0.0.1:{pg_port}/postgres"
        docker(
            "run", "--rm", "-d", "--name", rest_name, "--network", "host",
            "-e", f"PGRST_DB_URI={rest_uri}",
            "-e", "PGRST_DB_SCHEMAS=public",
            "-e", "PGRST_DB_ANON_ROLE=anon",
            "-e", f"PGRST_JWT_SECRET={JWT_SECRET}",
            "-e", f"PGRST_SERVER_PORT={rest_port}",
            "-e", f"PGRST_DB_MAX_ROWS={MIRA_CAP}",
            POSTGREST_IMAGE,
        )
        try:
            wait_for_postgrest(rest_port)
            token = jwt(USER_ID, int(time.time()) + 3600)
            mira_path = (
                "/portal_chat_messages?select=id"
                f"&thread_id=eq.{MIRA_THREAD}&order=created_at.desc,id.desc&limit={MIRA_ROWS}"
            )
            status, rows = rest_rows(rest_port, token, mira_path)
            mira_direct = {
                "status": status,
                "rows": len(rows) if isinstance(rows, list) else None,
                "target_present": isinstance(rows, list) and any(row.get("id") == MIRA_TARGET for row in rows),
                "error": None if isinstance(rows, list) else rows,
            }
            if status != 200 or mira_direct["rows"] != MIRA_CAP or mira_direct["target_present"]:
                raise RuntimeError(f"direct capped Mira fixture invalid: {mira_direct!r}")
            note_path = (
                "/community_note_messages?select=id"
                f"&thread_id=eq.{NOTE_THREAD}&order=created_at.desc,id.desc&limit={NOTE_ROWS - 1}"
            )
            status, rows = rest_rows(rest_port, token, note_path)
            note_direct = {
                "status": status,
                "rows": len(rows) if isinstance(rows, list) else None,
                "target_present": isinstance(rows, list) and any(row.get("id") == NOTE_TARGET for row in rows),
                "error": None if isinstance(rows, list) else rows,
            }
            if status != 200 or note_direct["rows"] != NOTE_CAP or note_direct["target_present"]:
                raise RuntimeError(f"direct capped note fixture invalid: {note_direct!r}")
            print(f"mira direct capped fixture: {json.dumps(mira_direct, sort_keys=True)}")
            print(f"note direct capped fixture: {json.dumps(note_direct, sort_keys=True)}")

            CoreGateway.postgrest_port = rest_port
            gateway_port = free_port()
            gateway = http.server.ThreadingHTTPServer(("127.0.0.1", gateway_port), CoreGateway)
            thread = threading.Thread(target=gateway.serve_forever, daemon=True)
            thread.start()
            core = run_core_example(gateway_port)
            print(f"conversation core paging probe: {json.dumps(core, sort_keys=True)}")
            expected = {
                "mira_rows": 50,
                "mira_target_present": True,
                "mira_has_more": True,
                "mira_older_rows": 1,
                "mira_oldest_present": True,
                "mira_older_has_more": False,
                "note_rows": 150,
                "note_target_present": True,
                "note_has_more": True,
                "note_older_rows": 1,
                "note_oldest_present": True,
                "note_older_has_more": False,
            }
            if core != expected:
                print(f"conversation paging boundary failure: {core!r}")
                return 1
            print("conversation paging probe passed")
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
