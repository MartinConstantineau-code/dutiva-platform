#!/usr/bin/env python3
"""Concurrent Invest row-sync evidence through real PostgREST.

The PostgreSQL and PostgREST containers are disposable loopback-only fixtures.
They prove the authenticated transport path; they are not a Supabase project,
production deployment, production migration or member-data test.
"""
from __future__ import annotations

import base64
import concurrent.futures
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
MIGRATIONS = ROOT / "backends/invest/supabase/migrations"
TESTS = ROOT / "backends/invest/supabase/tests"
POSTGRES_IMAGE = "postgres:18"
POSTGREST_IMAGE = "postgrest/postgrest:v14.1"
JWT_SECRET = secrets.token_urlsafe(48)
USER_ID = "68686868-6868-4868-8868-686868686868"
OP_SAME = "88888888-0000-4000-8000-000000000001"
ROW_SAME = "78787878-0000-4000-8000-000000000001"
OP_EDIT_A = "88888888-0000-4000-8000-000000000002"
OP_EDIT_B = "88888888-0000-4000-8000-000000000003"
ROW_EDIT = "78787878-0000-4000-8000-000000000002"
OP_RACE_UPSERT = "88888888-0000-4000-8000-000000000004"
OP_RACE_DELETE = "88888888-0000-4000-8000-000000000005"
ROW_RACE = "78787878-0000-4000-8000-000000000003"
ROW_LEGACY = "78787878-0000-4000-8000-000000000004"
ROW_RPC_DIRECT = "78787878-0000-4000-8000-000000000005"
ROW_MERGE = "78787878-0000-4000-8000-000000000006"
ROW_UPPER = "78787878-0000-4000-8000-00000000000a"
OP_RPC_DIRECT_DELETE = "88888888-0000-4000-8000-000000000006"
EXPORT_UNCONFIRMED = "79797979-0000-4000-8000-000000000001"
EXPORT_CONFIRMED = "79797979-0000-4000-8000-000000000002"
EXPORT_CHANGED = "79797979-0000-4000-8000-000000000003"
EXPORT_UNCONFIRMED_EMAIL = "export-unconfirmed@dutiva.ca"
EXPORT_CONFIRMED_EMAIL = "export-confirmed@dutiva.ca"
EXPORT_CHANGED_EMAIL = "export-changed@dutiva.ca"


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


def psql_scalar(port: int, sql: str) -> str:
    env = os.environ.copy()
    env["PGPASSWORD"] = "postgres"
    return run([
        "psql", "-h", "127.0.0.1", "-p", str(port), "-U", "postgres", "-tAX", "-c", sql,
    ], env=env).stdout.strip()


def jwt(sub: str, expires_at: int, email: str = "row-sync@test.dev") -> str:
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


def request(port: int, token: str, method: str, path: str, payload=None, prefer: str | None = None):
    body = None if payload is None else json.dumps(payload, separators=(",", ":")).encode()
    headers = {
        "content-type": "application/json",
        "authorization": f"Bearer {token}",
    }
    if prefer is not None:
        headers["prefer"] = prefer
    req = urllib.request.Request(
        f"http://127.0.0.1:{port}/{path}",
        data=body,
        method=method,
        headers=headers,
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


def rpc(port: int, token: str, payload: dict):
    return request(port, token, "POST", "rpc/invest_row_sync_write", payload)


def rest_write(port: int, token: str, method: str, path: str, payload=None, prefer: str | None = None):
    return request(port, token, method, path, payload, prefer)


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


def write_payload(operation: str, row: str, op: str, symbol: str | None = None):
    return {
        "p_operation_id": operation,
        "p_table": "invest_watchlist",
        "p_row_id": row,
        "p_op": op,
        "p_body": {} if symbol is None else {"asset_class": "etf", "symbol": symbol},
    }


def key_conflict(result) -> bool:
    return result[0] == 400 and isinstance(result[1], dict) and result[1].get("message") == "key_conflict"


def race_two(port: int, token: str, first: dict, second: dict):
    import threading
    barrier = threading.Barrier(3)

    def one(payload):
        barrier.wait()
        return rpc(port, token, payload)

    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        a = pool.submit(one, first)
        b = pool.submit(one, second)
        barrier.wait()
        return a.result(), b.result()


def wait_for_sleeping_write(pg_port: int):
    deadline = time.time() + 8
    while time.time() < deadline:
        count = psql_scalar(
            pg_port,
            "select count(*) from pg_stat_activity "
            "where pid <> pg_backend_pid() and wait_event_type = 'Timeout'",
        )
        if count != "0":
            return
        time.sleep(0.03)
    raise RuntimeError("timed row-sync write did not reach its test pause")


def row_tombstone_state(pg_port: int, row: str) -> str:
    return psql_scalar(
        pg_port,
        "select (select count(*) from public.invest_watchlist "
        f"where id = '{row}') || '|' || "
        "(select count(*) from public.invest_sync_tombstones "
        f"where user_id = '{USER_ID}' and coll = 'invest_watchlist' and row_id in "
        f"('{row}', upper('{row}')))",
    )


def watchlist_body(row: str, symbol: str, user: str = USER_ID):
    return {
        "id": row,
        "user_id": user,
        "asset_class": "etf",
        "symbol": symbol,
    }


def expect_2xx(result, label: str):
    if result[0] < 200 or result[0] >= 300:
        raise RuntimeError(f"{label} failed through PostgREST: {result!r}")


class CoreGateway(http.server.BaseHTTPRequestHandler):
    """Supabase-shaped loopback gateway in front of bare PostgREST.

    Product cores correctly speak Supabase's public `/rest/v1` and `/auth/v1`
    shapes. The disposable database fixture exposes bare PostgREST, so this
    adapter strips the REST prefix and answers only the synthetic sign-in and
    renewal calls needed by the probe. Bearer-token authorization itself is
    still enforced by PostgREST's real JWT verification.
    """

    postgrest_port = 0
    drop_first_row_sync = True
    dropped_row_sync = 0
    user_id = USER_ID
    email = "row-sync@test.dev"
    server_version = "DutivaInvestFixture/1"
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
            "access_token": jwt(self.user_id, now + 3600, self.email),
            "refresh_token": "fixture-refresh",
            "token_type": "bearer",
            "expires_in": 3600,
            "user": {"id": self.user_id, "email": self.email},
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
            if payload.get("email") != self.email or payload.get("token") != "123456":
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
                self.answer_json(200, {"id": self.user_id, "email": self.email})
            return True
        if self.path.startswith("/auth/v1/otp") and self.command == "POST":
            self.answer_json(200, {})
            return True
        return False

    def read_authorized_rows(self, path: str):
        request = urllib.request.Request(
            f"http://127.0.0.1:{self.postgrest_port}{path}",
            headers={"authorization": self.headers.get("authorization", "")},
        )
        try:
            with urllib.request.urlopen(request, timeout=20) as response:
                return response.status, json.loads(response.read() or b"null")
        except urllib.error.HTTPError as error:
            try:
                return error.code, json.loads(error.read() or b"null")
            except json.JSONDecodeError:
                return error.code, None

    def handle_any(self):
        if self.handle_auth():
            return
        if self.path.startswith("/functions/v1/invest-ai") and self.command == "POST":
            # Disposable edge read model: ask PostgREST with the caller's own
            # bearer, so migration 0066's real RLS decides which internal rows
            # are visible. This is not production edge deployment evidence.
            length = int(self.headers.get("content-length") or 0)
            body = self.rfile.read(length) if length else b"{}"
            try:
                payload = json.loads(body)
            except json.JSONDecodeError:
                payload = {}
            if payload.get("action") == "chat" and isinstance(payload.get("threadId"), str):
                # The turn itself is outside this row-sync fixture. Returning
                # the existing thread id makes the real public core reread the
                # transcript through the disposable PostgREST transport.
                self.answer_json(200, {"threadId": payload["threadId"], "crisis": False})
            elif payload.get("action") != "calls":
                self.answer_json(400, {"error": "unsupported_action"})
            else:
                call_status, calls = self.read_authorized_rows("/invest_calls?select=*")
                score_status, scores = self.read_authorized_rows("/invest_call_scores?select=*")
                theme_status, theme_rows = self.read_authorized_rows("/invest_idea_themes?select=theme")
                if call_status != 200 or score_status != 200 or theme_status != 200:
                    self.answer_json(502, {"error": "fixture_read_failed"})
                else:
                    themes = [row["theme"] for row in theme_rows]
                    self.answer_json(200, {
                        "calls": calls,
                        "scores": scores,
                        "ideaThemes": themes,
                        "ideaThemesCustomized": bool(themes),
                    })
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
        if (
            self.command == "POST"
            and target_path.startswith("/rpc/invest_row_sync_write")
            and status == 200
            and CoreGateway.drop_first_row_sync
        ):
            # The server committed the write, but the caller never receives
            # the response: the uncertainty a durable operation id exists for.
            CoreGateway.drop_first_row_sync = False
            CoreGateway.dropped_row_sync += 1
            self.close_connection = True
            return
        if status >= 400:
            import sys
            print(
                f"fixture upstream failure {self.command} {target_path} -> {status}: {raw[:500]!r}",
                file=sys.stderr,
                flush=True,
            )
        self.send_response(status)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(raw)))
        self.end_headers()
        try:
            if raw:
                self.wfile.write(raw)
        except BrokenPipeError:
            pass


def core_gateway(postgrest_port: int):
    CoreGateway.postgrest_port = postgrest_port
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), CoreGateway)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    return server


def run_core_example(
    example: str,
    gateway_port: int,
    user_id: str,
    email: str,
    label: str,
    drop_first_row_sync: bool = False,
    extra_args=(),
):
    """Drive one public-core example through the disposable gateway.

    Each run receives a fresh local vault, so a successful export proves the
    internal server rows reached a newly exported member copy rather than a
    pre-existing local cache.
    """
    CoreGateway.user_id = user_id
    CoreGateway.email = email
    CoreGateway.drop_first_row_sync = drop_first_row_sync
    CoreGateway.dropped_row_sync = 0
    with tempfile.TemporaryDirectory(prefix="invest-core-probe-") as core_dir:
        probe = run([
            "cargo", "run", "-q", "--manifest-path", ROOT / "Cargo.toml",
            "-p", "dutiva-core", "--example", example,
            "--features", "invest", "--",
            Path(core_dir) / "invest.db", f"http://127.0.0.1:{gateway_port}", email,
            *extra_args,
        ])
    lines = [line for line in probe.stdout.splitlines() if line.strip()]
    try:
        result = json.loads(lines[-1])
    except (IndexError, json.JSONDecodeError) as error:
        raise RuntimeError(f"{label} core probe gave no result object\n{probe.stdout}") from error
    print(f"{label}: {json.dumps(result, sort_keys=True)}")
    return result


def expect_export_counts(result, expected: int, label: str):
    actual = {
        key: result.get(key)
        for key in ("invest_calls", "invest_call_scores", "invest_idea_themes", "idea_cards")
    }
    wanted = {key: expected for key in actual}
    if actual != wanted:
        raise RuntimeError(f"{label} export internal-tier counts failed: wanted {wanted}, got {actual}")


def main():
    if not shutil.which("docker"):
        raise RuntimeError("docker is required for the disposable PostgreSQL/PostgREST containers")
    if not shutil.which("psql"):
        raise RuntimeError("psql is required for the disposable PostgreSQL fixture")
    if not shutil.which("cargo"):
        raise RuntimeError("cargo is required for the real Invest core probe")

    suffix = f"{os.getpid()}-{int(time.time())}"
    pg_name = f"invest-row-sync-pg-{suffix}"
    rest_name = f"invest-row-sync-rest-{suffix}"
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
            [
                "bash",
                str(ROOT / "tool" / "wait_postgres.sh"),
                "127.0.0.1",
                str(pg_port),
                "postgres",
                "postgres",
            ],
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
            f"insert into auth.users (id, email, email_confirmed_at) values ('{USER_ID}', 'row-sync@test.dev', now());",
            f"insert into auth.users (id, email, email_confirmed_at) values ('{EXPORT_UNCONFIRMED}', '{EXPORT_UNCONFIRMED_EMAIL}', null);",
            f"insert into auth.users (id, email, email_confirmed_at) values ('{EXPORT_CONFIRMED}', '{EXPORT_CONFIRMED_EMAIL}', now());",
            f"insert into auth.users (id, email, email_confirmed_at) values ('{EXPORT_CHANGED}', '{EXPORT_CHANGED_EMAIL}', now());",
            f"insert into public.invest_access (user_id, role, granted_by) values ('{USER_ID}', 'client', 'test');",
            "insert into public.invest_access (user_id, role, granted_by) values "
            f"('{EXPORT_UNCONFIRMED}', 'client', 'test'),"
            f"('{EXPORT_CONFIRMED}', 'client', 'test'),"
            f"('{EXPORT_CHANGED}', 'client', 'test') "
            "on conflict (user_id) do nothing;",
            "insert into public.invest_calls (id, user_id, symbol, asset_class, stance, size, placement, defaults_used, fingerprint) values "
            f"('79797979-1000-4000-8000-000000000001', '{EXPORT_UNCONFIRMED}', 'EUN', 'equity', 'hold', '{{}}', '{{}}', true, 'export-unconfirmed-call'),"
            f"('79797979-1000-4000-8000-000000000002', '{EXPORT_CONFIRMED}', 'ECF', 'equity', 'hold', '{{}}', '{{}}', true, 'export-confirmed-call'),"
            f"('79797979-1000-4000-8000-000000000003', '{EXPORT_CHANGED}', 'ECH', 'equity', 'hold', '{{}}', '{{}}', true, 'export-changed-call');",
            "insert into public.invest_call_scores (call_id, user_id, horizon_months, symbol, asset_class, stance) values "
            f"('79797979-1000-4000-8000-000000000001', '{EXPORT_UNCONFIRMED}', 1, 'EUN', 'equity', 'hold'),"
            f"('79797979-1000-4000-8000-000000000002', '{EXPORT_CONFIRMED}', 1, 'ECF', 'equity', 'hold'),"
            f"('79797979-1000-4000-8000-000000000003', '{EXPORT_CHANGED}', 1, 'ECH', 'equity', 'hold');",
            "insert into public.invest_idea_themes (user_id, theme) values "
            f"('{EXPORT_UNCONFIRMED}', 'export unconfirmed theme'),"
            f"('{EXPORT_CONFIRMED}', 'export confirmed theme'),"
            f"('{EXPORT_CHANGED}', 'export changed theme');",
            "insert into public.agent_suggestions (id, user_id, kind, title, payload, dedupe_key, status) values "
            f"('79797979-2000-4000-8000-000000000001', '{EXPORT_UNCONFIRMED}', 'idea', 'export unconfirmed idea', '{{}}', 'export-unconfirmed-idea', 'pending'),"
            f"('79797979-2000-4000-8000-000000000002', '{EXPORT_CONFIRMED}', 'idea', 'export confirmed idea', '{{}}', 'export-confirmed-idea', 'pending'),"
            f"('79797979-2000-4000-8000-000000000003', '{EXPORT_CHANGED}', 'idea', 'export changed idea', '{{}}', 'export-changed-idea', 'pending');",
        ]))

        rest_uri = (
            "postgresql://authenticator"
            f":{rest_password}@127.0.0.1:{pg_port}/postgres"
        )

        docker(
            "run", "--rm", "-d", "--name", rest_name, "--network", "host",
            "-e", f"PGRST_DB_URI={rest_uri}",
            "-e", "PGRST_DB_SCHEMAS=public",
            "-e", "PGRST_DB_ANON_ROLE=anon",
            "-e", f"PGRST_JWT_SECRET={JWT_SECRET}",
            "-e", f"PGRST_SERVER_PORT={rest_port}",
            "-e", "PGRST_DB_MAX_ROWS=1000",
            POSTGREST_IMAGE,
        )
        try:
            wait_for_postgrest(rest_port)
            token = jwt(USER_ID, int(time.time()) + 3600)

            same = write_payload(OP_SAME, ROW_SAME, "upsert", "XEQT.TO")
            same_a, same_b = race_two(rest_port, token, same, dict(same))
            if same_a[0] != 200 or same_b[0] != 200 or same_a[1] != same_b[1]:
                raise RuntimeError(f"exact concurrent retry failed: {same_a!r} / {same_b!r}")
            same_state = psql_scalar(
                pg_port,
                "select (select count(*) from public.invest_watchlist "
                f"where id = '{ROW_SAME}' and symbol = 'XEQT.TO') || '|' || "
                "(select count(*) from public.invest_sync_operations "
                f"where user_id = '{USER_ID}' and operation_id = '{OP_SAME}')",
            )
            if same_state != "1|1":
                raise RuntimeError(f"exact concurrent retry state failed: {same_state}")

            altered = write_payload(OP_SAME, ROW_SAME, "upsert", "VFV.TO")
            altered_result = rpc(rest_port, token, altered)
            if not key_conflict(altered_result):
                raise RuntimeError(f"altered operation reuse was not key_conflict: {altered_result!r}")
            exact_after = rpc(rest_port, token, same)
            if exact_after[0] != 200 or exact_after[1] != same_a[1]:
                raise RuntimeError(f"exact retry after key conflict failed: {exact_after!r} / {same_a!r}")

            edit_a = write_payload(OP_EDIT_A, ROW_EDIT, "upsert", "XIC.TO")
            edit_b = write_payload(OP_EDIT_B, ROW_EDIT, "upsert", "VCN.TO")
            edit_a_result, edit_b_result = race_two(rest_port, token, edit_a, edit_b)
            if edit_a_result[0] != 200 or edit_b_result[0] != 200:
                raise RuntimeError(f"concurrent device writes failed: {edit_a_result!r} / {edit_b_result!r}")
            edit_state = psql_scalar(
                pg_port,
                "select (select symbol || '|' || sync_revision from public.invest_watchlist "
                f"where id = '{ROW_EDIT}') || '|' || "
                "(select count(*) from public.invest_sync_operations "
                f"where user_id = '{USER_ID}' and row_id = '{ROW_EDIT}') || '|' || "
                "(select max((result->>'revision')::bigint) from public.invest_sync_operations "
                f"where user_id = '{USER_ID}' and row_id = '{ROW_EDIT}')",
            )
            parts = edit_state.split("|")
            if len(parts) != 4 or parts[0] not in ("XIC.TO", "VCN.TO") or parts[2] != "2" or parts[1] != parts[3]:
                raise RuntimeError(f"concurrent device ordering failed: {edit_state}")

            # A valid tombstone already exists for a row whose create has not
            # reached the server. Stretch the upsert's tombstone retirement,
            # then admit an independent delete through a second HTTP request.
            psql(pg_port, "-c", f"""
insert into public.invest_sync_tombstones (user_id, coll, row_id, deleted_at)
values ('{USER_ID}', 'invest_watchlist', '{ROW_RACE}', now());
create or replace function public.test_invest_postgrest_delete_pause()
returns trigger
language plpgsql
as $test$
begin
  if old.coll = 'invest_watchlist' and old.row_id = '{ROW_RACE}' then
    perform pg_sleep(0.7);
  end if;
  return old;
end;
$test$;
drop trigger if exists test_invest_postgrest_delete_pause on public.invest_sync_tombstones;
create trigger test_invest_postgrest_delete_pause
  before delete on public.invest_sync_tombstones
  for each row execute function public.test_invest_postgrest_delete_pause();
""")
            race_upsert = write_payload(OP_RACE_UPSERT, ROW_RACE, "upsert", "ZCN.TO")
            race_delete = write_payload(OP_RACE_DELETE, ROW_RACE, "delete")
            with concurrent.futures.ThreadPoolExecutor(max_workers=1) as pool:
                upsert_future = pool.submit(rpc, rest_port, token, race_upsert)
                wait_for_sleeping_write(pg_port)
                race_delete_result = rpc(rest_port, token, race_delete)
                race_upsert_result = upsert_future.result()
            if race_upsert_result[0] != 200 or race_delete_result[0] != 200:
                raise RuntimeError(
                    "never-present delete/upsert race failed through PostgREST: "
                    f"{race_upsert_result!r} / {race_delete_result!r}"
                )
            race_state = psql_scalar(
                pg_port,
                "select (select count(*) from public.invest_watchlist "
                f"where id = '{ROW_RACE}') || '|' || "
                "(select count(*) from public.invest_sync_tombstones "
                f"where user_id = '{USER_ID}' and coll = 'invest_watchlist' and row_id = '{ROW_RACE}') || '|' || "
                "(select count(*) from public.invest_sync_operations "
                f"where user_id = '{USER_ID}' and operation_id in ('{OP_RACE_UPSERT}', '{OP_RACE_DELETE}')) || '|' || "
                "(select (result->>'revision')::bigint from public.invest_sync_operations "
                f"where user_id = '{USER_ID}' and operation_id = '{OP_RACE_DELETE}') || '|' || "
                "(select (result->>'revision')::bigint from public.invest_sync_operations "
                f"where user_id = '{USER_ID}' and operation_id = '{OP_RACE_UPSERT}')",
            )
            parts = race_state.split("|")
            if len(parts) != 5 or parts[:3] != ["0", "1", "2"] or int(parts[3]) <= int(parts[4]):
                raise RuntimeError(f"never-present delete/upsert race ordering failed: {race_state}")

            # The exact original cutover shape: direct row delete, then a
            # separate tombstone upsert. The row trigger has already written
            # the tombstone; the legacy follow-up must remain a successful
            # server-stamped refresh rather than a compatibility failure.
            direct_insert = rest_write(
                rest_port, token, "POST", "invest_watchlist",
                watchlist_body(ROW_LEGACY, "XBB.TO"), prefer="return=minimal",
            )
            expect_2xx(direct_insert, "legacy direct insert")
            direct_delete = rest_write(
                rest_port, token, "DELETE",
                f"invest_watchlist?id=eq.{ROW_LEGACY}&user_id=eq.{USER_ID}",
            )
            expect_2xx(direct_delete, "legacy direct row delete")
            if row_tombstone_state(pg_port, ROW_LEGACY) != "0|1":
                raise RuntimeError(f"legacy direct delete did not write its tombstone: {row_tombstone_state(pg_port, ROW_LEGACY)}")
            legacy_tombstone = {
                "user_id": USER_ID,
                "coll": "invest_watchlist",
                "row_id": ROW_LEGACY,
                "deleted_at": "1999-01-01T00:00:00Z",
            }
            followup = rest_write(
                rest_port, token, "POST",
                "invest_sync_tombstones?on_conflict=user_id,coll,row_id",
                legacy_tombstone,
                prefer="resolution=merge-duplicates,return=minimal",
            )
            expect_2xx(followup, "legacy tombstone follow-up")
            stamped = psql_scalar(
                pg_port,
                "select case when deleted_at > now() - interval '1 minute' and sync_revision is not null "
                "then 1 else 0 end from public.invest_sync_tombstones "
                f"where user_id = '{USER_ID}' and coll = 'invest_watchlist' and row_id = '{ROW_LEGACY}'",
            )
            if stamped != "1":
                raise RuntimeError("legacy tombstone follow-up was not server stamped")
            erase = rest_write(
                rest_port, token, "DELETE",
                f"invest_sync_tombstones?user_id=eq.{USER_ID}&coll=eq.invest_watchlist&row_id=eq.{ROW_LEGACY}",
            )
            expect_2xx(erase, "direct tombstone delete attempt")
            if row_tombstone_state(pg_port, ROW_LEGACY) != "0|1":
                raise RuntimeError("direct tombstone delete erased ordering evidence")

            restore = rest_write(
                rest_port, token, "POST", "invest_watchlist",
                watchlist_body(ROW_LEGACY, "XBB.TO"), prefer="return=minimal",
            )
            expect_2xx(restore, "legacy row restore")
            if row_tombstone_state(pg_port, ROW_LEGACY) != "1|0":
                raise RuntimeError(f"legacy row restore did not retire tombstone: {row_tombstone_state(pg_port, ROW_LEGACY)}")
            late_followup = rest_write(
                rest_port, token, "POST",
                "invest_sync_tombstones?on_conflict=user_id,coll,row_id",
                legacy_tombstone,
                prefer="resolution=merge-duplicates,return=minimal",
            )
            expect_2xx(late_followup, "late legacy tombstone follow-up")
            if row_tombstone_state(pg_port, ROW_LEGACY) != "1|0":
                raise RuntimeError("late legacy tombstone follow-up recreated deletion evidence")

            # An RPC delete of a never-present row leaves evidence that a later
            # legacy direct create retires through the same write transaction.
            rpc_delete = rpc(
                rest_port, token,
                write_payload(OP_RPC_DIRECT_DELETE, ROW_RPC_DIRECT, "delete"),
            )
            if rpc_delete[0] != 200:
                raise RuntimeError(f"RPC never-present delete failed: {rpc_delete!r}")
            direct_after_rpc = rest_write(
                rest_port, token, "POST", "invest_watchlist",
                watchlist_body(ROW_RPC_DIRECT, "VUN.TO"), prefer="return=minimal",
            )
            expect_2xx(direct_after_rpc, "legacy direct insert after RPC delete")
            if row_tombstone_state(pg_port, ROW_RPC_DIRECT) != "1|0":
                raise RuntimeError("legacy direct insert after RPC delete did not retire tombstone")

            # A non-canonical valid UUID key is the same server row. The legacy
            # write is canonicalized before evidence is stored, so the restored
            # row retires it rather than leaving row plus tombstone.
            upper_key = ROW_UPPER[:-1] + ROW_UPPER[-1].upper()
            upper_tombstone = {
                "user_id": USER_ID,
                "coll": "invest_watchlist",
                "row_id": upper_key,
                "deleted_at": "1999-01-01T00:00:00Z",
            }
            upper_write = rest_write(
                rest_port, token, "POST",
                "invest_sync_tombstones?on_conflict=user_id,coll,row_id",
                upper_tombstone,
                prefer="resolution=merge-duplicates,return=minimal",
            )
            expect_2xx(upper_write, "uppercase legacy tombstone write")
            upper_restore = rest_write(
                rest_port, token, "POST", "invest_watchlist",
                watchlist_body(ROW_UPPER, "VIU.TO"), prefer="return=minimal",
            )
            expect_2xx(upper_restore, "uppercase legacy row restore")
            if row_tombstone_state(pg_port, ROW_UPPER) != "1|0":
                raise RuntimeError("uppercase tombstone key was not retired by the row restore")

            # Race the exact legacy existing-row shape through HTTP: direct
            # delete against direct merge-upsert. The delete is stretched while
            # writing tombstone evidence; the upsert must join admission rather
            # than overwrite the evidence outside the protocol.
            seed_merge = rest_write(
                rest_port, token, "POST", "invest_watchlist",
                watchlist_body(ROW_MERGE, "VCE.TO"), prefer="return=minimal",
            )
            expect_2xx(seed_merge, "legacy merge seed insert")
            psql(pg_port, "-c", f"""
create or replace function public.test_invest_postgrest_insert_pause()
returns trigger
language plpgsql
as $test$
begin
  if new.coll = 'invest_watchlist' and new.row_id = '{ROW_MERGE}' then
    perform pg_sleep(0.7);
  end if;
  return new;
end;
$test$;
drop trigger if exists test_invest_postgrest_insert_pause on public.invest_sync_tombstones;
create trigger test_invest_postgrest_insert_pause
  before insert on public.invest_sync_tombstones
  for each row execute function public.test_invest_postgrest_insert_pause();
""")
            merge_body = watchlist_body(ROW_MERGE, "VCE.TO")
            with concurrent.futures.ThreadPoolExecutor(max_workers=1) as pool:
                delete_future = pool.submit(
                    rest_write, rest_port, token, "DELETE",
                    f"invest_watchlist?id=eq.{ROW_MERGE}&user_id=eq.{USER_ID}",
                )
                wait_for_sleeping_write(pg_port)
                merge_result = rest_write(
                    rest_port, token, "POST", "invest_watchlist",
                    merge_body, prefer="resolution=merge-duplicates,return=minimal",
                )
                delete_result = delete_future.result()
            expect_2xx(delete_result, "legacy raced direct delete")
            expect_2xx(merge_result, "legacy raced merge-upsert")
            if row_tombstone_state(pg_port, ROW_MERGE) != "1|0":
                raise RuntimeError(
                    "legacy merge-upsert/delete race left invalid state: "
                    f"{row_tombstone_state(pg_port, ROW_MERGE)}"
                )

            # Drive the real public Invest core through the same authenticated
            # PostgREST transport. The loopback gateway only adapts Supabase's
            # public path/auth shape; every row write and read still passes
            # through PostgREST, its JWT verification, RLS, RPC receipts and
            # migration triggers.
            gateway = core_gateway(rest_port)
            try:
                gateway_port = gateway.server_address[1]
                probe_out = run_core_example(
                    "invest-row-sync-probe",
                    gateway_port,
                    USER_ID,
                    "row-sync@test.dev",
                    "row-sync core",
                    drop_first_row_sync=True,
                )
                if (
                    probe_out.get("pushed") != 1
                    or probe_out.get("rejected") != 0
                    or probe_out.get("delete_pushed") != 1
                    or probe_out.get("delete_rejected") != 0
                    or not probe_out.get("retried_after_lost_response")
                ):
                    raise RuntimeError(f"Invest core probe sync counts failed: {probe_out!r}")
                if CoreGateway.dropped_row_sync != 1:
                    raise RuntimeError(
                        "the committed row-sync response was not dropped before the core retry"
                    )
                client_state = row_tombstone_state(pg_port, probe_out["row_id"])
                if client_state != "0|1":
                    raise RuntimeError(
                        "Invest core delete did not reach the server row/tombstone boundary: "
                        f"{client_state}"
                    )
                receipt_count = psql_scalar(
                    pg_port,
                    "select count(*) from public.invest_sync_operations "
                    f"where user_id = '{USER_ID}' and row_id = '{probe_out['row_id']}'",
                )
                if receipt_count != "2":
                    raise RuntimeError(
                        "lost-response exact retry did not converge to one upsert receipt "
                        f"plus one delete receipt: {receipt_count}"
                    )

                unconfirmed_export = run_core_example(
                    "invest-export-probe",
                    gateway_port,
                    EXPORT_UNCONFIRMED,
                    EXPORT_UNCONFIRMED_EMAIL,
                    "unconfirmed export core",
                )
                expect_export_counts(unconfirmed_export, 0, "unconfirmed")

                confirmed_export = run_core_example(
                    "invest-export-probe",
                    gateway_port,
                    EXPORT_CONFIRMED,
                    EXPORT_CONFIRMED_EMAIL,
                    "confirmed export core",
                )
                expect_export_counts(confirmed_export, 1, "confirmed")

                changed_positive_export = run_core_example(
                    "invest-export-probe",
                    gateway_port,
                    EXPORT_CHANGED,
                    EXPORT_CHANGED_EMAIL,
                    "pre-change export core",
                )
                expect_export_counts(changed_positive_export, 1, "pre-change confirmed")
                psql(
                    pg_port,
                    "-c",
                    f"update auth.users set email='export-changed@example.ca' where id='{EXPORT_CHANGED}'",
                )
                stale_export = run_core_example(
                    "invest-export-probe",
                    gateway_port,
                    EXPORT_CHANGED,
                    EXPORT_CHANGED_EMAIL,
                    "stale-email export core",
                )
                expect_export_counts(stale_export, 0, "stale bearer email")

                cap_account = "68686868-0000-4000-8000-0000000000a1"
                watch_target = "ffffffff-0000-4000-8000-0000000001a1"
                recurring_target = "ffffffff-0000-4000-8000-0000000001a2"
                scenario_target = "ffffffff-0000-4000-8000-0000000001a3"

                def cap_uuid(prefix: str, index: int) -> str:
                    return f"{prefix}-0000-4000-8000-{index:012x}"

                psql(
                    pg_port,
                    "-c",
                    "insert into public.invest_accounts (id, user_id, name, kind, base_currency, cash_balance, status) values "
                    f"('{cap_account}', '{USER_ID}', 'Cap account', 'paper', 'CAD', 0, 'active')",
                )

                existing_watch = int(psql_scalar(
                    pg_port,
                    f"select count(*) from public.invest_watchlist where user_id = '{USER_ID}'",
                ))
                watch_rows = []
                for index in range(max(0, 1000 - existing_watch)):
                    row_id = cap_uuid("10000000", index)
                    watch_rows.append(
                        f"('{row_id}', '{USER_ID}', 'etf', 'CAP{index}', "
                        f"'2020-01-01T00:00:00+00:00'::timestamptz + interval '{index} minute')"
                    )
                for start in range(0, len(watch_rows), 100):
                    psql(
                        pg_port,
                        "-c",
                        "insert into public.invest_watchlist (id, user_id, asset_class, symbol, created_at) values\n"
                        + ",\n".join(watch_rows[start:start + 100]),
                    )
                psql(
                    pg_port,
                    "-c",
                    "insert into public.invest_watchlist (id, user_id, asset_class, symbol, created_at) values "
                    f"('{watch_target}', '{USER_ID}', 'etf', 'CAPTARGET', '2028-01-01T00:00:00+00:00')",
                )

                existing_recurring = int(psql_scalar(
                    pg_port,
                    f"select count(*) from public.invest_recurring_contributions where user_id = '{USER_ID}'",
                ))
                recurring_rows = []
                for index in range(max(0, 1000 - existing_recurring)):
                    row_id = cap_uuid("20000000", index)
                    recurring_rows.append(
                        f"('{row_id}', '{USER_ID}', '{cap_account}', 1, 'monthly', '2027-01-01', true, "
                        f"'2020-01-01T00:00:00+00:00'::timestamptz + interval '{index} minute')"
                    )
                for start in range(0, len(recurring_rows), 100):
                    psql(
                        pg_port,
                        "-c",
                        "insert into public.invest_recurring_contributions "
                        "(id, user_id, account_id, amount, cadence, next_run_on, enabled, created_at) values\n"
                        + ",\n".join(recurring_rows[start:start + 100]),
                    )
                psql(
                    pg_port,
                    "-c",
                    "insert into public.invest_recurring_contributions "
                    "(id, user_id, account_id, amount, cadence, next_run_on, enabled, created_at) values "
                    f"('{recurring_target}', '{USER_ID}', '{cap_account}', 1, 'monthly', '2027-01-01', true, "
                    "'2028-01-01T00:00:00+00:00')",
                )

                existing_scenarios = int(psql_scalar(
                    pg_port,
                    f"select count(*) from public.invest_stress_scenarios where user_id = '{USER_ID}'",
                ))
                scenario_rows = []
                for index in range(max(0, 1000 - existing_scenarios)):
                    row_id = cap_uuid("30000000", index)
                    scenario_rows.append(
                        f"('{row_id}', '{USER_ID}', 'cap scenario {index}', '[]'::jsonb, "
                        f"'2020-01-01T00:00:00+00:00'::timestamptz + interval '{index} minute')"
                    )
                for start in range(0, len(scenario_rows), 100):
                    psql(
                        pg_port,
                        "-c",
                        "insert into public.invest_stress_scenarios (id, user_id, name, shocks, created_at) values\n"
                        + ",\n".join(scenario_rows[start:start + 100]),
                    )
                psql(
                    pg_port,
                    "-c",
                    "insert into public.invest_stress_scenarios (id, user_id, name, shocks, created_at) values "
                    f"('{scenario_target}', '{USER_ID}', 'cap target', '[]'::jsonb, '2028-01-01T00:00:00+00:00')",
                )

                direct_queries = {
                    "watchlist": "invest_watchlist?select=id,asset_class,symbol,created_at&order=created_at.asc",
                    "recurring": "invest_recurring_contributions?select=id,account_id,amount::text,cadence,next_run_on,enabled,created_at&order=created_at.asc",
                    "scenarios": "invest_stress_scenarios?select=id,name,shocks,created_at&order=created_at.asc",
                }
                direct_targets = {
                    "watchlist": watch_target,
                    "recurring": recurring_target,
                    "scenarios": scenario_target,
                }
                direct_rows = {}
                for collection, path in direct_queries.items():
                    status, rows = request(rest_port, token, "GET", path)
                    if (
                        status != 200
                        or len(rows) != 1000
                        or any(row.get("id") == direct_targets[collection] for row in rows)
                    ):
                        raise RuntimeError(
                            f"the capped Invest {collection} first-page fixture diverged: "
                            f"status={status} rows={len(rows) if isinstance(rows, list) else rows!r}"
                        )
                    direct_rows[collection] = len(rows)

                cap_probe = run_core_example(
                    "invest-row-sync-probe",
                    gateway_port,
                    USER_ID,
                    "row-sync@test.dev",
                    "trades-cap core",
                    extra_args=("trades-cap", watch_target, recurring_target, scenario_target),
                )
                cap_expected = {
                    "watchlist_rows": 1001,
                    "watch_target_present": True,
                    "recurring_rows": 1001,
                    "recurring_target_present": True,
                    "scenario_rows": 1001,
                    "scenario_target_present": True,
                }
                for key, want in cap_expected.items():
                    if cap_probe.get(key) != want:
                        raise RuntimeError(
                            "complete Invest trades paging omitted server-held rows: "
                            f"{key}={cap_probe.get(key)!r} want={want!r} result={cap_probe!r}"
                        )
                print(
                    "invest core trades pagination probe: "
                    + json.dumps(
                        {
                            "direct_rows": direct_rows,
                            **cap_probe,
                        },
                        sort_keys=True,
                    )
                )

                position_user = "79797979-0000-4000-8000-0000000000b2"
                position_email = "position-cap@test.dev"
                position_account = "68686868-0000-4000-8000-0000000000b1"
                position_target = "ffffffff-0000-4000-8000-0000000001b1"
                psql(
                    pg_port,
                    "-c",
                    "\n".join([
                        f"insert into auth.users (id, email, email_confirmed_at) values ('{position_user}', '{position_email}', now());",
                        f"insert into public.invest_access (user_id, role, granted_by) values ('{position_user}', 'client', 'test');",
                        "insert into public.invest_accounts (id, user_id, name, kind, base_currency, cash_balance, status) values "
                        f"('{position_account}', '{position_user}', 'Position cap account', 'paper', 'CAD', 0, 'active');",
                    ]),
                )
                position_rows = []
                for index in range(1000):
                    row_id = cap_uuid("40000000", index)
                    position_rows.append(
                        f"('{row_id}', '{position_user}', '{position_account}', 'etf', 'PCAP{index}', 1, 1, 'CAD', "
                        f"'2020-01-01T00:00:00+00:00'::timestamptz + interval '{index} minute')"
                    )
                for start in range(0, len(position_rows), 100):
                    psql(
                        pg_port,
                        "-c",
                        "insert into public.invest_positions "
                        "(id, user_id, account_id, asset_class, symbol, quantity, avg_cost, currency, created_at) values\n"
                        + ",\n".join(position_rows[start:start + 100]),
                    )
                psql(
                    pg_port,
                    "-c",
                    "insert into public.invest_positions "
                    "(id, user_id, account_id, asset_class, symbol, quantity, avg_cost, currency, created_at) values "
                    f"('{position_target}', '{position_user}', '{position_account}', 'etf', 'PCAPTARGET', 1, 1, 'CAD', "
                    "'2028-01-01T00:00:00+00:00')",
                )
                position_token = jwt(position_user, int(time.time()) + 3600, position_email)
                position_status, position_first_page = request(
                    rest_port,
                    position_token,
                    "GET",
                    "invest_positions?select=id,account_id,asset_class,symbol,quantity::text,"
                    "avg_cost::text,currency,target_weight_pct::text,last_price::text&order=created_at.asc",
                )
                if (
                    position_status != 200
                    or len(position_first_page) != 1000
                    or any(row.get("id") == position_target for row in position_first_page)
                ):
                    raise RuntimeError(
                        "the capped Invest positions first-page fixture diverged: "
                        f"status={position_status} rows={len(position_first_page) if isinstance(position_first_page, list) else position_first_page!r}"
                    )
                position_probe = run_core_example(
                    "invest-row-sync-probe",
                    gateway_port,
                    position_user,
                    position_email,
                    "positions-cap core",
                    extra_args=("positions-cap", position_target),
                )
                if position_probe.get("position_rows") != 1001 or position_probe.get("target_present") is not True:
                    raise RuntimeError(
                        "complete Invest positions paging omitted server-held rows: "
                        f"result={position_probe!r}"
                    )
                print(
                    "invest core positions pagination probe: "
                    + json.dumps(
                        {
                            "direct_rows": len(position_first_page),
                            **position_probe,
                        },
                        sort_keys=True,
                    )
                )
                checkup_user = "79797979-0000-4000-8000-0000000000c2"
                checkup_email = "checkups-cap@test.dev"
                psql(
                    pg_port,
                    "-c",
                    "\n".join([
                        f"insert into auth.users (id, email, email_confirmed_at) values ('{checkup_user}', '{checkup_email}', now());",
                        f"insert into public.invest_access (user_id, role, granted_by) values ('{checkup_user}', 'client', 'test');",
                    ]),
                )
                checkup_targets = {
                    "checkups": "ffffffff-0000-4000-8000-0000000000c1",
                    "goals": "ffffffff-0000-4000-8000-0000000000c2",
                    "topics": "ffffffff-0000-4000-8000-0000000000c3",
                    "rules": "ffffffff-0000-4000-8000-0000000000c4",
                }
                checkup_specs = {
                    "checkups": (
                        "invest_theses",
                        "(id, user_id, asset_class, symbol, thesis, created_at)",
                        "50000000",
                        lambda row_id, index: (
                            f"('{row_id}', '{checkup_user}', 'etf', 'CCAP{index}', 'cap thesis {index}', "
                            f"'2020-01-01T00:00:00+00:00'::timestamptz + interval '{index} minute')"
                        ),
                        lambda target: (
                            f"('{target}', '{checkup_user}', 'etf', 'CCAPTARGET', 'cap target thesis', "
                            "'2028-01-01T00:00:00+00:00')"
                        ),
                    ),
                    "goals": (
                        "invest_goals",
                        "(id, user_id, title, metric, op, target, created_at)",
                        "51000000",
                        lambda row_id, index: (
                            f"('{row_id}', '{checkup_user}', 'cap goal {index}', 'position_count', 'gte', {index + 1}, "
                            f"'2020-01-01T00:00:00+00:00'::timestamptz + interval '{index} minute')"
                        ),
                        lambda target: (
                            f"('{target}', '{checkup_user}', 'cap target goal', 'position_count', 'gte', 1001, "
                            "'2028-01-01T00:00:00+00:00')"
                        ),
                    ),
                    "topics": (
                        "invest_scan_items",
                        "(id, user_id, theme, direction, created_at)",
                        "52000000",
                        lambda row_id, index: (
                            f"('{row_id}', '{checkup_user}', 'economy', 'monitor', "
                            f"'2020-01-01T00:00:00+00:00'::timestamptz + interval '{index} minute')"
                        ),
                        lambda target: (
                            f"('{target}', '{checkup_user}', 'economy', 'monitor', "
                            "'2028-01-01T00:00:00+00:00')"
                        ),
                    ),
                    "rules": (
                        "invest_strategies",
                        "(id, user_id, name, created_at)",
                        "53000000",
                        lambda row_id, index: (
                            f"('{row_id}', '{checkup_user}', 'cap rule {index}', "
                            f"'2020-01-01T00:00:00+00:00'::timestamptz + interval '{index} minute')"
                        ),
                        lambda target: (
                            f"('{target}', '{checkup_user}', 'cap target rule', "
                            "'2028-01-01T00:00:00+00:00')"
                        ),
                    ),
                }
                direct_checkup_rows = {}
                for collection, (table, columns, prefix, filler_sql, target_sql) in checkup_specs.items():
                    rows = []
                    for index in range(1000):
                        row_id = cap_uuid(prefix, index)
                        rows.append(filler_sql(row_id, index))
                    for start in range(0, len(rows), 100):
                        psql(
                            pg_port,
                            "-c",
                            f"insert into public.{table} {columns} values\n"
                            + ",\n".join(rows[start:start + 100]),
                        )
                    psql(
                        pg_port,
                        "-c",
                        f"insert into public.{table} {columns} values " + target_sql(checkup_targets[collection]),
                    )
                    status, first_page = request(
                        rest_port,
                        jwt(checkup_user, int(time.time()) + 3600, checkup_email),
                        "GET",
                        f"{table}?select=id&order=created_at.asc",
                    )
                    if (
                        status != 200
                        or len(first_page) != 1000
                        or any(row.get("id") == checkup_targets[collection] for row in first_page)
                    ):
                        raise RuntimeError(
                            f"the capped Invest {collection} first-page fixture diverged: "
                            f"status={status} rows={len(first_page) if isinstance(first_page, list) else first_page!r}"
                        )
                    direct_checkup_rows[collection] = len(first_page)
                checkup_probe = run_core_example(
                    "invest-row-sync-probe",
                    gateway_port,
                    checkup_user,
                    checkup_email,
                    "checkups-cap core",
                    extra_args=(
                        "checkups-cap",
                        checkup_targets["checkups"],
                        checkup_targets["goals"],
                        checkup_targets["topics"],
                        checkup_targets["rules"],
                    ),
                )
                checkup_expected = {
                    "checkup_rows": 1001,
                    "checkup_target_present": True,
                    "goal_rows": 1001,
                    "goal_target_present": True,
                    "topic_rows": 1001,
                    "topic_target_present": True,
                    "rule_rows": 1001,
                    "rule_target_present": True,
                }
                for key, want in checkup_expected.items():
                    if checkup_probe.get(key) != want:
                        raise RuntimeError(
                            "complete Invest check-up collection paging omitted server-held rows: "
                            f"{key}={checkup_probe.get(key)!r} want={want!r} result={checkup_probe!r}"
                        )
                print(
                    "invest core check-ups pagination probe: "
                    + json.dumps(
                        {
                            "direct_rows": direct_checkup_rows,
                            **checkup_probe,
                        },
                        sort_keys=True,
                    )
                )
                price_user = "79797979-0000-4000-8000-0000000000d1"
                price_email = "prices-cap@test.dev"
                price_account = "79797979-0000-4000-8000-00000000d101"
                price_target = "PZZTARGET"
                psql(
                    pg_port,
                    "-c",
                    "\n".join([
                        f"insert into auth.users (id, email, email_confirmed_at) values ('{price_user}', '{price_email}', now());",
                        f"insert into public.invest_access (user_id, role, granted_by) values ('{price_user}', 'client', 'test');",
                        "insert into public.invest_accounts (id, user_id, name, kind, base_currency, cash_balance, status) values "
                        f"('{price_account}', '{price_user}', 'cap account', 'paper', 'CAD', 0, 'active');",
                    ]),
                )
                price_symbols = [f"P{index:04d}" for index in range(1000)] + [price_target]
                position_rows = []
                market_rows = []
                for index, symbol in enumerate(price_symbols):
                    position_rows.append(
                        f"('{cap_uuid('60000000', index)}', '{price_user}', '{price_account}', 'equity', '{symbol}', 1, 10, 'CAD', "
                        f"'2020-01-01T00:00:00+00:00'::timestamptz + interval '{index} minute')"
                    )
                    market_rows.append(
                        f"('equity', '{symbol}', null, {20 + index}, '2026-01-01T00:00:00+00:00', 'feed')"
                    )
                position_columns = "(id, user_id, account_id, asset_class, symbol, quantity, avg_cost, currency, created_at)"
                market_columns = "(asset_class, symbol, user_id, price, as_of, source)"
                for start in range(0, len(position_rows), 100):
                    psql(
                        pg_port,
                        "-c",
                        f"insert into public.invest_positions {position_columns} values\n"
                        + ",\n".join(position_rows[start:start + 100]),
                    )
                for start in range(0, len(market_rows), 100):
                    psql(
                        pg_port,
                        "-c",
                        f"insert into public.invest_market_snapshots {market_columns} values\n"
                        + ",\n".join(market_rows[start:start + 100]),
                    )
                quoted_symbols = ",".join(f"%22{symbol}%22" for symbol in sorted(price_symbols))
                price_status, price_first_page = request(
                    rest_port,
                    jwt(price_user, int(time.time()) + 3600, price_email),
                    "GET",
                    f"invest_market_snapshots?select=symbol&symbol=in.({quoted_symbols})",
                )
                price_target_first = isinstance(price_first_page, list) and any(
                    row.get("symbol") == price_target for row in price_first_page
                )
                if (
                    price_status != 200
                    or len(price_first_page) != 1000
                    or price_target_first
                ):
                    raise RuntimeError(
                        "the capped Invest market-price first-page fixture diverged: "
                        f"status={price_status} rows={len(price_first_page) if isinstance(price_first_page, list) else price_first_page!r}"
                    )
                price_probe = run_core_example(
                    "invest-row-sync-probe",
                    gateway_port,
                    price_user,
                    price_email,
                    "prices-cap core",
                    extra_args=("prices-cap", price_target),
                )
                if (
                    price_probe.get("snapshot_priced_rows") != 1001
                    or price_probe.get("target_unpriced") is not False
                ):
                    raise RuntimeError(
                        "capped Invest market-price reads omitted server-held rows: "
                        f"rows={price_probe.get('snapshot_priced_rows')} "
                        f"target_unpriced={price_probe.get('target_unpriced')} result={price_probe!r}"
                    )
                print(
                    "invest core market-price chunking probe: "
                    + json.dumps(
                        {
                            "direct_rows": len(price_first_page),
                            "direct_target_present": price_target_first,
                            **price_probe,
                        },
                        sort_keys=True,
                    )
                )
                thread_user = "79797979-0000-4000-8000-0000000000e1"
                thread_email = "thread-cap@test.dev"
                tally_thread = "79797979-0000-4000-8000-00000000e101"
                message_target = "ffffffff-0000-4000-8000-0000000000e1"
                psql(
                    pg_port,
                    "-c",
                    "\n".join([
                        f"insert into auth.users (id, email, email_confirmed_at) values ('{thread_user}', '{thread_email}', now());",
                        f"insert into public.invest_access (user_id, role, granted_by) values ('{thread_user}', 'client', 'test');",
                        "insert into public.invest_chat_threads (id, user_id, title, created_at, updated_at) values "
                        f"('{tally_thread}', '{thread_user}', 'cap thread', '2020-01-01T00:00:00+00:00', '2020-01-01T00:00:00+00:00');",
                    ]),
                )
                message_rows = []
                for index in range(1000):
                    message_rows.append(
                        f"('{cap_uuid('61000000', index)}', '{tally_thread}', '{thread_user}', 'user', 'cap message {index}', "
                        f"'2020-01-01T00:00:00+00:00'::timestamptz + interval '{index} minute')"
                    )
                message_rows.append(
                    f"('{message_target}', '{tally_thread}', '{thread_user}', 'user', 'cap target message', "
                    "'2028-01-01T00:00:00+00:00')"
                )
                message_columns = "(id, thread_id, user_id, role, content, created_at)"
                for start in range(0, len(message_rows), 100):
                    psql(
                        pg_port,
                        "-c",
                        f"insert into public.invest_chat_messages {message_columns} values\n"
                        + ",\n".join(message_rows[start:start + 100]),
                    )
                message_status, message_first_page = request(
                    rest_port,
                    jwt(thread_user, int(time.time()) + 3600, thread_email),
                    "GET",
                    f"invest_chat_messages?select=id&thread_id=eq.{tally_thread}&order=created_at.asc",
                )
                message_target_first = isinstance(message_first_page, list) and any(
                    row.get("id") == message_target for row in message_first_page
                )
                if (
                    message_status != 200
                    or len(message_first_page) != 1000
                    or message_target_first
                ):
                    raise RuntimeError(
                        "the capped Tally transcript first-page fixture diverged: "
                        f"status={message_status} rows={len(message_first_page) if isinstance(message_first_page, list) else message_first_page!r}"
                    )
                thread_probe = run_core_example(
                    "invest-row-sync-probe",
                    gateway_port,
                    thread_user,
                    thread_email,
                    "thread-cap core",
                    extra_args=("thread-cap", tally_thread, message_target),
                )
                if thread_probe.get("message_rows") != 1001 or thread_probe.get("target_present") is not True:
                    raise RuntimeError(
                        "capped Tally transcript reads omitted server-held rows: "
                        f"rows={thread_probe.get('message_rows')} target={thread_probe.get('target_present')} "
                        f"result={thread_probe!r}"
                    )
                print(
                    "invest core Tally transcript pagination probe: "
                    + json.dumps(
                        {
                            "direct_rows": len(message_first_page),
                            "direct_target_present": message_target_first,
                            **thread_probe,
                        },
                        sort_keys=True,
                    )
                )
                account_user = "79797979-0000-4000-8000-0000000000f1"
                account_email = "accounts-cap@test.dev"
                account_target = "ffffffff-0000-4000-8000-0000000000f1"
                charter_target = "ffffffff-0000-4000-8000-0000000000f2"
                mute_target = "ZZZTARGET+,/"
                psql(
                    pg_port,
                    "-c",
                    "\n".join([
                        f"insert into auth.users (id, email, email_confirmed_at) values ('{account_user}', '{account_email}', now());",
                        f"insert into public.invest_access (user_id, role, granted_by) values ('{account_user}', 'client', 'test');",
                    ]),
                )
                account_rows = []
                charter_rows = []
                mute_rows = []
                for index in range(1000):
                    created = f"'2020-01-01T00:00:00+00:00'::timestamptz + interval '{index} minute'"
                    account_rows.append(
                        f"('{cap_uuid('70000000', index)}', '{account_user}', 'cap account {index}', 'paper', 'CAD', 0, 'active', {created})"
                    )
                    version = index + 1
                    charter_status = "signed" if version == 1000 else "superseded"
                    charter_rows.append(
                        f"('{cap_uuid('71000000', index)}', '{account_user}', {version}, '{charter_status}', '{{}}'::jsonb, {created})"
                    )
                    mute_rows.append(
                        f"('{account_user}', 'MUTE{index:04d}', {created})"
                    )
                account_rows.append(
                    f"('{account_target}', '{account_user}', 'cap target account', 'paper', 'CAD', 0, 'active', '2028-01-01T00:00:00+00:00')"
                )
                charter_rows.append(
                    f"('{charter_target}', '{account_user}', 0, 'draft', '{{}}'::jsonb, '2028-01-01T00:00:00+00:00')"
                )
                mute_rows.append(
                    f"('{account_user}', '{mute_target}', '2028-01-01T00:00:00+00:00')"
                )
                for table, columns, rows in (
                    ("invest_accounts", "(id, user_id, name, kind, base_currency, cash_balance, status, created_at)", account_rows),
                    ("invest_charters", "(id, user_id, version, status, body, created_at)", charter_rows),
                    ("invest_news_source_mutes", "(user_id, source, created_at)", mute_rows),
                ):
                    for start in range(0, len(rows), 100):
                        psql(
                            pg_port,
                            "-c",
                            f"insert into public.{table} {columns} values\n"
                            + ",\n".join(rows[start:start + 100]),
                        )
                account_token = jwt(account_user, int(time.time()) + 3600, account_email)
                direct_account_rows = {}
                for name, path, target, key in (
                    ("accounts", "invest_accounts?select=id&order=created_at.asc", account_target, "id"),
                    ("charters", "invest_charters?select=id,version,status&order=version.desc", charter_target, "id"),
                    ("mutes", "invest_news_source_mutes?select=source", mute_target, "source"),
                ):
                    status, first_page = request(rest_port, account_token, "GET", path)
                    rows_in_page = len(first_page) if isinstance(first_page, list) else None
                    target_first = isinstance(first_page, list) and any(row.get(key) == target for row in first_page)
                    if status != 200 or rows_in_page != 1000 or target_first:
                        raise RuntimeError(
                            f"the capped Invest {name} first-page fixture diverged: "
                            f"status={status} rows={rows_in_page} target={target_first}"
                        )
                    direct_account_rows[f"{name}_rows"] = rows_in_page
                    direct_account_rows[f"{name}_target_present"] = target_first
                account_probe = run_core_example(
                    "invest-row-sync-probe",
                    gateway_port,
                    account_user,
                    account_email,
                    "accounts-cap core",
                    extra_args=("accounts-cap", account_target, charter_target, mute_target),
                )
                account_expected = {
                    "account_rows": 1001,
                    "account_target_present": True,
                    "charter_target_present": True,
                    "mute_rows": 1001,
                    "mute_target_present": True,
                }
                for key, want in account_expected.items():
                    if account_probe.get(key) != want:
                        raise RuntimeError(
                            "capped Invest account/Charter/mute reads omitted server-held rows: "
                            f"{key}={account_probe.get(key)!r} want={want!r} result={account_probe!r}"
                        )
                print(
                    "invest core account/Charter/mute pagination probe: "
                    + json.dumps(
                        {
                            "direct_rows": direct_account_rows,
                            **account_probe,
                        },
                        sort_keys=True,
                    )
                )

                news_user = "79797979-0000-4000-8000-000000000121"
                news_email = "news-url@test.dev"
                news_target_symbol = "ZZZTARGET"
                news_target = "ffffffff-0000-4000-8000-000000000121"
                news_decoy = "ffffffff-0000-4000-8000-000000000122"
                psql(
                    pg_port,
                    "-c",
                    "\n".join([
                        f"insert into auth.users (id, email, email_confirmed_at) values ('{news_user}', '{news_email}', now());",
                        f"insert into public.invest_access (user_id, role, granted_by) values ('{news_user}', 'client', 'test');",
                        "insert into public.invest_accounts (id, user_id, name, kind, base_currency, cash_balance, status) values "
                        f"('79797979-0000-4000-8000-000000000122', '{news_user}', 'news account', 'paper', 'CAD', 0, 'active');",
                        "insert into public.invest_positions (id, user_id, account_id, asset_class, symbol, quantity, avg_cost, currency) values "
                        f"('ffffffff-0000-4000-8000-000000000123', '{news_user}', '79797979-0000-4000-8000-000000000122', 'equity', '{news_target_symbol}', 1, 10, 'CAD');",
                    ]),
                )
                news_symbols = [f"N{index:05d}" for index in range(6000)] + [news_target_symbol]
                news_watch_rows = []
                for index, symbol in enumerate(news_symbols):
                    created = f"'2020-01-01T00:00:00+00:00'::timestamptz + interval '{index} minute'"
                    news_watch_rows.append(
                        f"('{cap_uuid('72000000', index)}', '{news_user}', 'equity', '{symbol}', {created})"
                    )
                for start in range(0, len(news_watch_rows), 100):
                    psql(
                        pg_port,
                        "-c",
                        "insert into public.invest_watchlist (id, user_id, asset_class, symbol, created_at) values\n"
                        + ",\n".join(news_watch_rows[start:start + 100]),
                    )
                news_base = "'2026-12-23T12:00:00+00:00'::timestamptz"
                headline_rows = []
                for index in range(99):
                    symbol = news_symbols[index]
                    headline_rows.append(
                        f"('{cap_uuid('73000000', index)}', '{symbol}', 'Company {index} announces a contract', "
                        f"'https://example.test/news/{index}', 'Fixture', {news_base} - interval '{index} minute', null, 'event')"
                    )
                headline_rows.append(
                    f"('{news_target}', '{news_target_symbol}', 'Target company announces a contract', "
                    f"'https://example.test/news/target', 'Fixture', {news_base} - interval '99 minute', null, 'event')"
                )
                headline_rows.append(
                    f"('{news_decoy}', '{news_target_symbol}', 'Decoy company announces a contract', "
                    f"'https://example.test/news/decoy', 'Fixture', {news_base} - interval '100 minute', null, 'event')"
                )
                for index in range(101, 150):
                    symbol = news_symbols[index]
                    headline_rows.append(
                        f"('{cap_uuid('74000000', index)}', '{symbol}', 'Older company {index} announces a contract', "
                        f"'https://example.test/news/older/{index}', 'Fixture', {news_base} - interval '{index} minute', null, 'event')"
                    )
                for index in range(20):
                    headline_rows.append(
                        f"('{cap_uuid('75000000', index)}', 'OUT{index:03d}', 'Out of scope company {index} announces a contract', "
                        f"'https://example.test/news/out/{index}', 'Fixture', {news_base} + interval '{index} minute', null, 'event')"
                    )
                for start in range(0, len(headline_rows), 100):
                    psql(
                        pg_port,
                        "-c",
                        "insert into public.invest_market_news (id, symbol, title, url, source, published_at, via_theme, kind) values\n"
                        + ",\n".join(headline_rows[start:start + 100]),
                    )
                def large_news_path(scope_symbols):
                    listed = ",".join(f"%22{symbol}%22" for symbol in scope_symbols)
                    return (
                        "invest_market_news?select=id,symbol,title,url,source,published_at,via_theme,kind"
                        f"&or=(symbol.eq.,symbol.in.({listed}))&order=published_at.desc.nullslast&limit=100"
                    )
                news_token = jwt(news_user, int(time.time()) + 3600, news_email)
                short_status, short_rows = request(
                    rest_port, news_token, "GET", large_news_path(news_symbols[:3])
                )
                long_path = large_news_path(news_symbols)
                try:
                    long_status, long_answer = request(rest_port, news_token, "GET", long_path)
                    long_error = long_answer if isinstance(long_answer, dict) else None
                except (ConnectionError, OSError) as error:
                    long_status = 0
                    long_error = {"transport_error": f"{type(error).__name__}: {error}"}
                if short_status != 200 or not isinstance(short_rows, list) or long_status == 200:
                    raise RuntimeError(
                        "the large Invest news URL fixture diverged: "
                        f"short={short_status} long={long_status} bytes={len(long_path.encode())}"
                    )
                news_probe = run_core_example(
                    "invest-row-sync-probe",
                    gateway_port,
                    news_user,
                    news_email,
                    "news-url-cap core",
                    extra_args=("news-url-cap", news_target_symbol, news_target, news_decoy),
                )
                if news_probe.get("target_present") is not True or news_probe.get("decoy_present") is not False:
                    raise RuntimeError(
                        "server-scoped Invest news read missed the exact top-100 boundary: "
                        f"result={news_probe!r}"
                    )
                print(
                    "invest core server-scoped news probe: "
                    + json.dumps(
                        {
                            "symbols": len(news_symbols),
                            "long_status": long_status,
                            "long_url_bytes": len(long_path.encode()),
                            "long_error": long_error,
                            **news_probe,
                        },
                        sort_keys=True,
                    )
                )
            finally:
                gateway.shutdown()
                gateway.server_close()

            print(
                "invest row-sync PostgREST concurrency passed: exact retry/key conflict, "
                "device-order and never-present races, legacy direct delete/upsert compatibility, "
                "late/uppercase tombstones, RPC-delete/direct-create, merge/delete race, "
                "and real-core lost-response retry plus upsert/delete round trip; "
                "confirmed/unconfirmed/stale internal-tier export counts"
            )
        finally:
            docker("rm", "-f", rest_name, check=False)
    finally:
        docker("rm", "-f", pg_name, check=False)


if __name__ == "__main__":
    main()
