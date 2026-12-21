#!/usr/bin/env python3
"""Expired-JWT evidence for Invest's realized export through real PostgREST.

The database and PostgREST containers are disposable loopback-only fixtures.
They prove the transport/refusal boundary; they are not a Supabase project,
production deployment or member-data test.
"""
from __future__ import annotations

import base64
import hashlib
import hmac
import json
import os
from pathlib import Path
import secrets
import shutil
import socket
import subprocess
import time
import urllib.error
import urllib.request

ROOT = Path(__file__).resolve().parents[4]
MIGRATIONS = ROOT / "backends/invest/supabase/migrations"
TESTS = ROOT / "backends/invest/supabase/tests"
POSTGRES_IMAGE = "postgres:18"
POSTGREST_IMAGE = "postgrest/postgrest:v14.1"
JWT_SECRET = secrets.token_urlsafe(48)
USER_ID = "55555555-5555-4555-8555-555555555571"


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


def jwt(sub: str, expires_at: int) -> str:
    def part(value) -> str:
        raw = json.dumps(value, separators=(",", ":")).encode()
        return base64.urlsafe_b64encode(raw).decode().rstrip("=")

    header = part({"alg": "HS256", "typ": "JWT"})
    claims = part({
        "iss": "supabase-demo",
        "role": "authenticated",
        "sub": sub,
        "email": "export-auth@test.dev",
        "iat": expires_at - 7200,
        "exp": expires_at,
    })
    signed = f"{header}.{claims}".encode()
    signature = base64.urlsafe_b64encode(
        hmac.new(JWT_SECRET.encode(), signed, hashlib.sha256).digest()
    ).decode().rstrip("=")
    return f"{header}.{claims}.{signature}"


def rpc(port: int, token: str):
    body = json.dumps({
        "p_start": "2026-01-01T00:00:00Z",
        "p_end": "2027-01-01T00:00:00Z",
    }).encode()
    request = urllib.request.Request(
        f"http://127.0.0.1:{port}/rpc/invest_realized_fills_export",
        data=body,
        method="POST",
        headers={
            "content-type": "application/json",
            "authorization": f"Bearer {token}",
        },
    )
    try:
        with urllib.request.urlopen(request, timeout=10) as response:
            return response.status, json.loads(response.read())
    except urllib.error.HTTPError as error:
        raw = error.read()
        try:
            payload = json.loads(raw)
        except json.JSONDecodeError:
            payload = {"raw": raw.decode("utf-8", "replace")}
        return error.code, payload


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


def main():
    if not shutil.which("docker"):
        raise RuntimeError("docker is required for the disposable PostgreSQL/PostgREST containers")
    if not shutil.which("psql"):
        raise RuntimeError("psql is required for the disposable PostgreSQL fixture")

    suffix = f"{os.getpid()}-{int(time.time())}"
    pg_name = f"invest-export-auth-pg-{suffix}"
    rest_name = f"invest-export-auth-rest-{suffix}"
    pg_port = free_port()
    rest_port = free_port()
    docker(
        "run", "--rm", "-d", "--name", pg_name,
        "-e", "POSTGRES_PASSWORD=postgres",
        "-p", f"127.0.0.1:{pg_port}:5432",
        POSTGRES_IMAGE,
    )
    try:
        deadline = time.time() + 30
        first_success = None
        while True:
            ready = docker("exec", pg_name, "pg_isready", "-U", "postgres", check=False)
            if ready.returncode == 0:
                try:
                    probe = psql(pg_port, "-tAc", "select 1").stdout.strip()
                except RuntimeError:
                    probe = ""
                if probe == "1":
                    if first_success is None:
                        first_success = time.time()
                    elif time.time() - first_success >= 2:
                        break
                else:
                    first_success = None
            if time.time() >= deadline:
                raise RuntimeError("disposable PostgreSQL did not become ready")
            # The image first listens on a temporary initialization server,
            # stops it, then starts the durable one; require readiness to
            # survive that restart interval.
            time.sleep(0.2)

        psql(pg_port, "-f", TESTS / "local_shims.sql")
        for migration in sorted(MIGRATIONS.glob("*.sql")):
            psql(pg_port, "-f", migration)
        rest_password = secrets.token_urlsafe(18)
        psql(pg_port, "-c", "\n".join([
            f"create role authenticator login password '{rest_password}' noinherit;",
            "grant anon, authenticated to authenticator;",
            f"insert into auth.users (id, email, email_confirmed_at) values ('{USER_ID}', 'export-auth@test.dev', now());",
            f"insert into public.invest_access (user_id, role, granted_by) values ('{USER_ID}', 'client', 'test');",
            "insert into public.invest_order_fills (user_id, side, quantity, price, currency, avg_cost_at_fill, filled_at) values "
            f"('{USER_ID}', 'sell', 1, 25, 'USD', 20, '2026-03-01T00:00:00Z');",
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
            POSTGREST_IMAGE,
        )
        try:
            wait_for_postgrest(rest_port)
            now = int(time.time())
            valid_status, valid_body = rpc(rest_port, jwt(USER_ID, now + 3600))
            expired_status, expired_body = rpc(rest_port, jwt(USER_ID, now - 60))
            if valid_status != 200 or not isinstance(valid_body, list) or len(valid_body) != 1:
                raise RuntimeError(f"valid bearer export failed: {valid_status} {valid_body!r}")
            if valid_body[0].get("currency") != "USD":
                raise RuntimeError(f"valid bearer export lost the fill currency: {valid_body[0]!r}")
            if expired_status != 401 or expired_body.get("message") != "JWT expired":
                raise RuntimeError(f"expired bearer was not refused as JWT expired: {expired_status} {expired_body!r}")
            if isinstance(expired_body, list):
                raise RuntimeError("expired bearer returned export rows")
            print(
                "realized export PostgREST auth passed: "
                f"valid=200 rows=1 currency={valid_body[0].get('currency')!r} "
                f"expired=401 message={expired_body.get('message')!r}"
            )
        finally:
            docker("rm", "-f", rest_name, check=False)
    finally:
        docker("rm", "-f", pg_name, check=False)


if __name__ == "__main__":
    main()
