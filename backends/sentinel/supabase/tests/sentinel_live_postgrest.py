#!/usr/bin/env python3
"""Disposable PostgreSQL/PostgREST/core evidence for Sentinel managed control.

This harness uses no production project and no device execution path. It proves
that the real Rust core reaches the real migrated RPC surface through HTTP and
PostgREST JWT/RLS, including foreign-asset non-enumeration.
"""
import base64
import hashlib
import hmac
import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ROOT = Path(__file__).resolve().parents[4]
TESTS = Path(__file__).resolve().parent
PG = "dutiva-sentinel-live-pg"
REST = "dutiva-sentinel-live-rest"
JWT_SECRET = "disposable-sentinel-live-secret-32b"
USER = "00000000-0000-0000-0000-000000000001"
FOREIGN_ASSET = "00000000-0000-0000-0000-0000000000a0"
ENROLLMENT = "00000000-0000-0000-0000-0000000000e1"


def free_port():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


REST_PORT = free_port()
PROXY_PORT = free_port()


class SupabaseShapeProxy(BaseHTTPRequestHandler):
    """Test-only `/rest/v1` adapter in front of bare PostgREST."""

    def do_GET(self):
        if self.path.startswith("/auth/v1/user"):
            token = (self.headers.get("authorization") or "").removeprefix("Bearer ")
            if token != member_jwt():
                payload = json.dumps({"message": "invalid JWT"}).encode()
                self.send_response(401)
            else:
                payload = json.dumps({
                    "id": USER,
                    "aud": "authenticated",
                    "role": "authenticated",
                    "email": "sentinel-live@example.test",
                }).encode()
                self.send_response(200)
            self.send_header("content-type", "application/json")
            self.send_header("content-length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)
            return
        self.forward()

    def forward(self):
        length = int(self.headers.get("content-length") or "0")
        body = self.rfile.read(length) if length else None
        path = self.path
        if path.startswith("/rest/v1"):
            path = path[len("/rest/v1"):] or "/"
        req = urllib.request.Request(
            f"http://127.0.0.1:{REST_PORT}{path}", data=body, method=self.command,
        )
        for name, value in self.headers.items():
            if name.lower() not in {"host", "content-length", "connection"}:
                req.add_header(name, value)
        try:
            with urllib.request.urlopen(req, timeout=15) as upstream:
                payload = upstream.read()
                status = upstream.status
                headers = upstream.headers.items()
        except urllib.error.HTTPError as upstream:
            payload = upstream.read()
            status = upstream.code
            headers = upstream.headers.items()
        self.send_response(status)
        for name, value in headers:
            if name.lower() not in {"connection", "transfer-encoding", "content-length"}:
                self.send_header(name, value)
        self.send_header("content-length", str(len(payload)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(payload)

    def do_POST(self):
        self.forward()

    def do_PATCH(self):
        self.forward()

    def do_DELETE(self):
        self.forward()

    def do_HEAD(self):
        self.forward()

    def log_message(self, *_args):
        return


def jwt_part(value):
    raw = json.dumps(value, separators=(",", ":")).encode()
    return base64.urlsafe_b64encode(raw).rstrip(b"=")


def jwt(role, sub=None):
    header = jwt_part({"alg": "HS256", "typ": "JWT"})
    payload_data = {"role": role, "iat": 1766000000, "exp": 1899000000}
    if sub:
        payload_data["sub"] = sub
    payload = jwt_part(payload_data)
    sig = hmac.new(JWT_SECRET.encode(), header + b"." + payload, hashlib.sha256).digest()
    return (header + b"." + payload + b"." + base64.urlsafe_b64encode(sig).rstrip(b"=")).decode()


def member_jwt():
    return jwt("authenticated", USER)


def run(args, **kwargs):
    return subprocess.run(args, check=True, text=True, **kwargs)


def docker(*args, **kwargs):
    return run(["docker", *args], **kwargs)


def psql(port, sql):
    env = os.environ.copy()
    env["PGPASSWORD"] = "test"
    run([
        "psql", "-X", "-v", "ON_ERROR_STOP=1", "-h", "127.0.0.1", "-p", str(port),
        "-U", "postgres", "-d", "postgres", "-c", sql,
    ], env=env, stdout=subprocess.DEVNULL)


def psql_scalar(port, sql):
    env = os.environ.copy()
    env["PGPASSWORD"] = "test"
    return subprocess.check_output([
        "psql", "-X", "-A", "-t", "-v", "ON_ERROR_STOP=1", "-h", "127.0.0.1", "-p", str(port),
        "-U", "postgres", "-d", "postgres", "-c", sql,
    ], env=env, text=True).strip()


def cargo_test(test_name, env):
    cargo = shutil.which("cargo") or "/home/ubuntu/.cargo/bin/cargo"
    result = subprocess.run([
        cargo, "test", "-q", "-p", "dutiva-core", "--no-default-features", "--features", "sentinel",
        test_name, "--", "--ignored", "--nocapture",
    ], cwd=ROOT, env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if result.returncode != 0:
        raise RuntimeError(f"{test_name} failed\n{result.stdout}")
    return result.stdout


def main():
    subprocess.run(["docker", "rm", "-f", PG], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    subprocess.run(["docker", "rm", "-f", REST], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    proxy = None
    tempdir = Path(tempfile.mkdtemp(prefix="sentinel-live-core-"))
    try:
        docker("run", "--rm", "-d", "--name", PG, "-e", "POSTGRES_PASSWORD=test",
               "-p", "127.0.0.1::5432", "postgres:18", stdout=subprocess.DEVNULL)
        consecutive_ready = 0
        for _ in range(80):
            ready = subprocess.run(["docker", "exec", PG, "pg_isready", "-U", "postgres"],
                                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            consecutive_ready = consecutive_ready + 1 if ready.returncode == 0 else 0
            if consecutive_ready >= 4:
                break
            time.sleep(0.5)
        else:
            raise RuntimeError("PostgreSQL did not become ready")
        port_line = subprocess.check_output(["docker", "port", PG, "5432/tcp"], text=True).strip().splitlines()[0]
        pg_port = int(port_line.rsplit(":", 1)[1])
        env = os.environ.copy()
        env["PGPASSWORD"] = "test"
        run([
            "psql", "-X", "-v", "ON_ERROR_STOP=1", "-h", "127.0.0.1", "-p", str(pg_port),
            "-U", "postgres", "-d", "postgres", "-f", str(TESTS / "sentinel_live_fixture.sql"),
        ], cwd=TESTS, env=env, stdout=subprocess.DEVNULL)

        docker(
            "run", "--rm", "-d", "--name", REST, "--network", "host",
            "-e", f"PGRST_DB_URI=postgres://authenticator:postgrest-local@127.0.0.1:{pg_port}/postgres",
            "-e", "PGRST_DB_SCHEMAS=public",
            "-e", "PGRST_DB_ANON_ROLE=anon",
            "-e", f"PGRST_JWT_SECRET={JWT_SECRET}",
            "-e", f"PGRST_SERVER_PORT={REST_PORT}",
            "-e", "PGRST_SERVER_HOST=127.0.0.1",
            "postgrest/postgrest:v14.1",
            stdout=subprocess.DEVNULL,
        )
        for _ in range(60):
            try:
                urllib.request.urlopen(f"http://127.0.0.1:{REST_PORT}/", timeout=1).close()
                break
            except urllib.error.HTTPError:
                break
            except Exception:
                time.sleep(0.5)
        else:
            logs = subprocess.run(["docker", "logs", REST], text=True, stdout=subprocess.PIPE,
                                  stderr=subprocess.STDOUT).stdout
            raise RuntimeError(f"PostgREST did not become ready\n{logs}")

        proxy = ThreadingHTTPServer(("127.0.0.1", PROXY_PORT), SupabaseShapeProxy)
        threading.Thread(target=proxy.serve_forever, daemon=True).start()
        test_env = os.environ.copy()
        test_env.update({
            "SENTINEL_LIVE_API_URL": f"http://127.0.0.1:{PROXY_PORT}",
            "SENTINEL_LIVE_ANON_KEY": "disposable-anon-key",
            "SENTINEL_LIVE_ACCESS_TOKEN": member_jwt(),
            "SENTINEL_LIVE_USER_ID": USER,
            "SENTINEL_LIVE_DB": str(tempdir / "sentinel-live.db"),
            "SENTINEL_LIVE_FOREIGN_ASSET": FOREIGN_ASSET,
        })
        first = cargo_test("sentinel_live_managed_invitation_round_trip", test_env)
        print(first, end="")
        if "SENTINEL_LIVE_INVITATION_PASSED" not in first:
            raise RuntimeError("first live core completion marker absent")
        values = dict(
            line.split("=", 1) for line in first.splitlines()
            if line.startswith("SENTINEL_LIVE_") and "=" in line
        )
        org = values["SENTINEL_LIVE_ORG"]
        asset = values["SENTINEL_LIVE_ASSET"]
        psql(pg_port, f"""
          insert into public.sentinel_managed_enrollments
            (id,organization_id,asset_id,key_fingerprint,public_key_hex,enrolled_by,created_at,expires_at)
          values ('{ENROLLMENT}','{org}','{asset}',
            encode(extensions.digest(decode(repeat('f',64),'hex'),'sha256'),'hex'),repeat('f',64),
            '{USER}',now()-interval '1 day',now()+interval '29 days');
        """)
        test_env["SENTINEL_LIVE_ASSET"] = asset
        test_env["SENTINEL_LIVE_ENROLLMENT"] = ENROLLMENT
        audit_export_path = tempdir / "sentinel-managed-audit-export.json"
        test_env["SENTINEL_LIVE_AUDIT_EXPORT"] = str(audit_export_path)
        second = cargo_test("sentinel_live_managed_enrollment_revocation", test_env)
        print(second, end="")
        if "SENTINEL_LIVE_REVOCATION_PASSED" not in second:
            raise RuntimeError("second live core completion marker absent")
        if "SENTINEL_LIVE_OFFBOARDING_PASSED" not in second:
            raise RuntimeError("offboarding live core completion marker absent")
        if "SENTINEL_LIVE_AUDIT_EXPORT_PASSED" not in second:
            raise RuntimeError("audit-export live core completion marker absent")
        revocations = psql_scalar(pg_port, f"""
          select count(*) from public.sentinel_managed_enrollment_revocations
          where organization_id='{org}' and asset_id='{asset}' and enrollment_id='{ENROLLMENT}'
        """)
        outstanding = psql_scalar(pg_port, f"""
          select count(*) from public.sentinel_managed_invitations
          where organization_id='{org}' and asset_id='{asset}'
            and consumed_at is null and withdrawn_at is null
        """)
        offboardings = psql_scalar(pg_port, f"""
          select count(*) from public.sentinel_managed_asset_offboardings
          where organization_id='{org}' and asset_id='{asset}'
        """)
        archived = psql_scalar(pg_port, f"""
          select archived_at is not null from public.sentinel_assets
          where organization_id='{org}' and id='{asset}'
        """)
        audit = psql_scalar(pg_port, f"""
          select string_agg(outcome,'>' order by sequence)
          from public.sentinel_managed_audit_events
          where organization_id='{org}' and action='offboard_asset'
            and detail->>'target_asset_id'='{asset}'
        """)
        assert revocations == "1", (revocations, second)
        assert outstanding == "0", (outstanding, second)
        assert offboardings == "1", (offboardings, second)
        assert archived == "t", (archived, second)
        assert audit == "offboarded>already_offboarded", (audit, second)
        verified = subprocess.run(
            [sys.executable, str(ROOT / "tool" / "sentinel_audit_verify.py"), str(audit_export_path)],
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
        )
        print(verified.stdout, end="")
        assert verified.returncode == 0, (verified.returncode, verified.stdout)
        assert "row(s) verified" in verified.stdout, verified.stdout
        print("SENTINEL LIVE POSTGREST CORE PASSED")
    finally:
        if proxy is not None:
            proxy.shutdown()
            proxy.server_close()
        subprocess.run(["docker", "rm", "-f", REST], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        subprocess.run(["docker", "rm", "-f", PG], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        shutil.rmtree(tempdir, ignore_errors=True)


if __name__ == "__main__":
    main()
