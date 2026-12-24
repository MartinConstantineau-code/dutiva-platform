#!/usr/bin/env python3
"""HR/Careers capped-read paging evidence through real PostgREST.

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
from datetime import datetime, timedelta, timezone
import urllib.error
import urllib.request

ROOT = Path(__file__).resolve().parents[4]
POSTGRES_IMAGE = "postgres:18"
POSTGREST_IMAGE = "postgrest/postgrest:v14.1"
JWT_SECRET = secrets.token_urlsafe(48)
USER_ID = "69696969-6969-4696-8969-696969696969"
EMAIL = "hr-careers-paging@test.dev"
ORG_ID = "57575757-5757-4575-8757-575757575757"
PROFILE_ID = "aaaaaaaa-0000-4000-8000-000000000001"
EMPLOYEE_ROWS = 1001
POSTING_ROWS = 1001
APPLICATION_ROWS = 501
CAP = 500
EMPLOYEE_TARGET = f"11111111-0000-4000-8000-{1000:012x}"
POSTING_TARGET = f"22222222-0000-4000-8000-{1000:012x}"
APPLICATION_TARGET = f"bbbbbbbb-0000-4000-8000-{500:012x}"
INVITATION_ROWS = 501
INVITATION_TARGET = f"cccccccc-0000-4000-8000-{500:012x}"
LAW_ROWS = 501
LAW_TARGET = f"dddddddd-0000-4000-8000-{500:012x}"
LAW_EXPLICIT_CAP = 50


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
    server_version = "DutivaHrCareersFixture/1"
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
        f"insert into auth.users (id, email, email_confirmed_at) values ('{USER_ID}', '{EMAIL}', now());",
        f"insert into public.organizations (id, name) values ('{ORG_ID}', 'Fixture HR');",
        "insert into public.organization_members (organization_id, user_id, role, status) values "
        f"('{ORG_ID}', '{USER_ID}', 'owner', 'active');",
        f"insert into public.candidate_profiles (id, user_id, name, email) values ('{PROFILE_ID}', '{USER_ID}', 'Ada Candidate', '{EMAIL}');",
    ]
    employees = []
    for index in range(EMPLOYEE_ROWS):
        row_id = f"11111111-0000-4000-8000-{index:012x}"
        employees.append(f"('{row_id}', '{ORG_ID}', 'Person {index}', 'terminated')")
    postings = []
    for index in range(POSTING_ROWS):
        row_id = f"22222222-0000-4000-8000-{index:012x}"
        postings.append(
            f"('{row_id}', '{ORG_ID}', 'Posting {index}', 'Operations', 'Ottawa, ON', 'Full-time', "
            f"'Description {index}', 'Scenario {index}', 'active', '2026-12-01T00:00:00+00:00', null, 'posting-{index}')"
        )
    applications = []
    for index in range(APPLICATION_ROWS):
        row_id = f"bbbbbbbb-0000-4000-8000-{index:012x}"
        posting_id = f"22222222-0000-4000-8000-{index:012x}"
        applications.append(f"('{row_id}', '{PROFILE_ID}', '{posting_id}')")
    laws = []
    law_start = datetime(2026, 12, 1, tzinfo=timezone.utc)
    for index in range(LAW_ROWS):
        row_id = f"dddddddd-0000-4000-8000-{index:012x}"
        detected = law_start + timedelta(minutes=LAW_ROWS - 1 - index)
        stamp = detected.isoformat().replace("+00:00", "+00")
        laws.append(
            f"('{row_id}', 'Ontario', 'Law {index}', 'https://example.ca/law-{index}', "
            f"'change', 'machine_curated', '{stamp}')"
        )
    invitations = []
    for index in range(INVITATION_ROWS):
        row_id = f"cccccccc-0000-4000-8000-{index:012x}"
        invitations.append(
            f"('{row_id}', '{ORG_ID}', 'invitee-{index}@test.dev', 'member', 'pending', "
            f"'2027-01-02T00:00:00+00', '2026-12-19T00:{index // 60:02}:{index % 60:02}+00')"
        )
    for values, statement in (
        (employees, "insert into public.employees (id, organization_id, name, status) values"),
        (postings, "insert into public.hr_job_postings (id, organization_id, title, department, location, type, description, work_sample_scenario, status, posted_date, closing_date, slug) values"),
        (applications, "insert into public.candidate_applications (id, candidate_id, job_posting_id) values"),
        (invitations, "insert into public.organization_invitations (id, organization_id, email, role, status, expires_at, created_at) values"),
        (laws, "insert into public.law_updates (id, jurisdiction, law_name, url, event_type, review_status, detected_at) values"),
    ):
        for start in range(0, len(values), 100):
            seed.append(statement + "\n" + ",\n".join(values[start:start + 100]) + ";")
    for statement in seed:
        psql(pg_port, "-c", statement)


def run_core_example(example: str, gateway_port: int, *extra_args):
    with tempfile.TemporaryDirectory(prefix=f"{example}-") as core_dir:
        probe = run([
            "cargo", "run", "-q", "--manifest-path", ROOT / "Cargo.toml",
            "-p", "dutiva-core", "--example", example,
            "--features", "careers" if example.startswith("careers") else "hr", "--",
            Path(core_dir) / "core.db", f"http://127.0.0.1:{gateway_port}", EMAIL,
            *extra_args,
        ])
    lines = [line for line in probe.stdout.splitlines() if line.strip()]
    try:
        return json.loads(lines[-1])
    except (IndexError, json.JSONDecodeError) as error:
        raise RuntimeError(f"{example} gave no result object\n{probe.stdout}") from error


def main() -> int:
    for executable in ("docker", "psql", "cargo"):
        if not shutil.which(executable):
            raise RuntimeError(f"{executable} is required")
    suffix = f"{os.getpid()}-{int(time.time())}"
    pg_name = f"hr-careers-paging-pg-{suffix}"
    rest_name = f"hr-careers-paging-rest-{suffix}"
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
        replay_env = os.environ.copy()
        replay_env.update({
            "PGHOST": "127.0.0.1",
            "PGPORT": str(pg_port),
            "PGUSER": "postgres",
            "PGPASSWORD": "postgres",
            "PGDATABASE": "postgres",
        })
        print("replaying HR/Careers migration history", flush=True)
        run(["python3", ROOT / "tool/backend_hr_apply_sql.py", "schema-only"], env=replay_env)
        print("HR/Careers migration replay passed", flush=True)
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
            direct_checks = {
                "employees": (
                    f"employees?select=*&organization_id=eq.{ORG_ID}&order=id.asc&limit=1000",
                    EMPLOYEE_TARGET,
                    EMPLOYEE_ROWS,
                ),
                "public_job_postings": (
                    "public_job_postings?select=*&order=id.asc&limit=1000",
                    POSTING_TARGET,
                    POSTING_ROWS,
                ),
                "candidate_applications": (
                    f"candidate_applications?select=*&candidate_id=eq.{PROFILE_ID}&order=id.asc&limit=1000",
                    APPLICATION_TARGET,
                    APPLICATION_ROWS,
                ),
                "organization_invitations": (
                    f"organization_invitations?select=id,email,role,expires_at,created_at&organization_id=eq.{ORG_ID}&status=eq.pending&order=id.asc&limit=500",
                    INVITATION_TARGET,
                    INVITATION_ROWS,
                ),
            }
            direct = {}
            for table, (path, target, _rows) in direct_checks.items():
                status, rows = request(rest_port, token, "GET", path)
                direct[table] = {
                    "status": status,
                    "rows": len(rows) if isinstance(rows, list) else None,
                    "target_present": isinstance(rows, list) and any(row.get("id") == target for row in rows),
                }
                if status != 200 or direct[table]["rows"] != CAP or direct[table]["target_present"]:
                    raise RuntimeError(f"direct capped {table} fixture invalid: {direct[table]!r}")
            print(f"hr/careers direct capped fixture: {json.dumps(direct, sort_keys=True)}")
            law_path = (
                "law_updates?select=id,jurisdiction,law_name,url,reference_url,change_summary,"
                "ai_analysis_en,ai_analysis_fr,review_status,detected_at"
                "&event_type=eq.change&jurisdiction=in.(Ontario,Quebec,Federal)"
                "&order=detected_at.desc&limit=50"
            )
            status, rows = request(rest_port, token, "GET", law_path)
            direct_law = {
                "status": status,
                "rows": len(rows) if isinstance(rows, list) else None,
                "target_present": isinstance(rows, list) and any(row.get("id") == LAW_TARGET for row in rows),
            }
            if (
                status != 200
                or direct_law["rows"] != LAW_EXPLICIT_CAP
                or direct_law["target_present"]
            ):
                raise RuntimeError(f"direct explicitly capped law fixture invalid: {direct_law!r}")
            print(f"hr direct explicit law fixture: {json.dumps(direct_law, sort_keys=True)}")

            gateway_port = free_port()
            CoreGateway.postgrest_port = rest_port
            gateway = http.server.ThreadingHTTPServer(("127.0.0.1", gateway_port), CoreGateway)
            thread = threading.Thread(target=gateway.serve_forever, daemon=True)
            thread.start()
            hr = run_core_example(
                "hr-paging-probe", gateway_port, EMPLOYEE_TARGET, INVITATION_TARGET, LAW_TARGET
            )
            print(f"hr core paging probe: {json.dumps(hr, sort_keys=True)}")
            careers = run_core_example(
                "careers-paging-probe", gateway_port, POSTING_TARGET, APPLICATION_TARGET
            )
            print(f"careers core paging probe: {json.dumps(careers, sort_keys=True)}")
            expected_hr = {
                "people_rows": EMPLOYEE_ROWS,
                "target_present": True,
                "invitation_rows": INVITATION_ROWS,
                "invitation_target_present": True,
                "law_rows": LAW_ROWS,
                "law_target_present": True,
            }
            expected_careers = {
                "posting_rows": POSTING_ROWS,
                "posting_target_present": True,
                "application_rows": APPLICATION_ROWS,
                "application_target_present": True,
            }
            if hr != expected_hr or careers != expected_careers:
                print(f"hr/careers paging boundary failure: hr={hr!r} careers={careers!r}")
                return 1
            print("hr/careers paging probes passed")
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
