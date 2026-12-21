#!/usr/bin/env python3
"""Internal-tier confirmation evidence through real PostgREST.

The database and PostgREST containers are disposable loopback-only fixtures.
They prove the direct REST boundary with synthetic identities; they are not a
Supabase project, production deployment or member-data test.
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

UNCONFIRMED = "66666666-0000-4000-8000-000000000001"
CONFIRMED = "66666666-0000-4000-8000-000000000002"
CHANGED = "66666666-0000-4000-8000-000000000003"
ADMIN = "66666666-0000-4000-8000-000000000004"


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
    return psql(port, "-tAX", "-c", sql).stdout.strip()


def jwt(sub: str, email: str, expires_at: int) -> str:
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


def rest(port: int, method: str, path: str, token: str, body=None):
    raw = None if body is None else json.dumps(body, separators=(",", ":")).encode()
    request = urllib.request.Request(
        f"http://127.0.0.1:{port}{path}",
        data=raw,
        method=method,
        headers={
            "content-type": "application/json",
            "authorization": f"Bearer {token}",
        },
    )
    try:
        with urllib.request.urlopen(request, timeout=10) as response:
            payload = response.read()
    except urllib.error.HTTPError as error:
        payload = error.read()
        try:
            decoded = json.loads(payload)
        except json.JSONDecodeError:
            decoded = {"raw": payload.decode("utf-8", "replace")}
        return error.code, decoded
    try:
        decoded = json.loads(payload)
    except json.JSONDecodeError:
        decoded = {"raw": payload.decode("utf-8", "replace")}
    return response.status, decoded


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


def fixture_sql() -> str:
    rows = []
    for suffix, symbol in (("001", "UNC"), ("002", "CFM"), ("003", "CHG"), ("004", "ADM")):
        user = f"66666666-0000-4000-8000-0000000000{suffix[-2:]}"
        call = f"66666666-1000-4000-8000-0000000000{suffix[-2:]}"
        rows.append(
            "insert into public.invest_calls "
            "(id, user_id, symbol, asset_class, stance, size, placement, defaults_used, fingerprint) values "
            f"('{call}', '{user}', '{symbol}', 'equity', 'hold', '{{}}', '{{}}', true, '{symbol.lower()}-call');"
        )
        rows.append(
            "insert into public.invest_call_scores "
            "(call_id, user_id, horizon_months, symbol, asset_class, stance) values "
            f"('{call}', '{user}', 1, '{symbol}', 'equity', 'hold');"
        )
        rows.append(
            "insert into public.invest_idea_themes (user_id, theme) values "
            f"('{user}', '{symbol.lower()} theme');"
        )
        rows.append(
            "insert into public.agent_suggestions (id, user_id, kind, title, payload, dedupe_key, status) values "
            f"('66666666-2000-4000-8000-0000000000{suffix[-2:]}', '{user}', 'idea', '{symbol} idea', '{{}}', 'live-{symbol}', 'pending');"
        )
    return "\n".join([
        "insert into auth.users (id, email, email_confirmed_at) values "
        f"('{UNCONFIRMED}', 'unconfirmed@dutiva.ca', null), "
        f"('{CONFIRMED}', 'confirmed@dutiva.ca', now()), "
        f"('{CHANGED}', 'changed@dutiva.ca', now()), "
        f"('{ADMIN}', 'admin@example.ca', now());",
        "insert into public.invest_access (user_id, role, granted_by) values "
        f"('{UNCONFIRMED}', 'client', 'test'), "
        f"('{CONFIRMED}', 'client', 'test'), "
        f"('{CHANGED}', 'client', 'test'), "
        f"('{ADMIN}', 'admin', 'test') "
        "on conflict (user_id) do update set role = excluded.role;",
        *rows,
    ])


def expect_empty(port: int, token: str, label: str):
    for table in ("invest_calls", "invest_call_scores", "invest_idea_themes"):
        status, body = rest(port, "GET", f"/{table}?select=id", token)
        if status != 200 or body != []:
            raise RuntimeError(f"{label}: {table} was not empty: {status} {body!r}")
    status, body = rest(port, "GET", "/agent_suggestions?select=id&kind=eq.idea", token)
    if status != 200 or body != []:
        raise RuntimeError(f"{label}: idea suggestions were not empty: {status} {body!r}")


def main():
    if not shutil.which("docker"):
        raise RuntimeError("docker is required for the disposable PostgreSQL/PostgREST containers")
    if not shutil.which("psql"):
        raise RuntimeError("psql is required for the disposable PostgreSQL fixture")

    suffix = f"{os.getpid()}-{int(time.time())}"
    pg_name = f"invest-internal-tier-pg-{suffix}"
    rest_name = f"invest-internal-tier-rest-{suffix}"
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
            fixture_sql(),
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
            unconfirmed_token = jwt(UNCONFIRMED, "unconfirmed@dutiva.ca", now + 3600)
            confirmed_token = jwt(CONFIRMED, "confirmed@dutiva.ca", now + 3600)
            changed_token = jwt(CHANGED, "changed@dutiva.ca", now + 3600)
            admin_token = jwt(ADMIN, "admin@example.ca", now + 3600)

            expect_empty(rest_port, unconfirmed_token, "unconfirmed internal-domain bearer")

            status, calls = rest(rest_port, "GET", "/invest_calls?select=symbol", confirmed_token)
            if status != 200 or calls != [{"symbol": "CFM"}]:
                raise RuntimeError(f"confirmed bearer did not read exactly its own call: {status} {calls!r}")
            status, scores = rest(rest_port, "GET", "/invest_call_scores?select=symbol", confirmed_token)
            if status != 200 or scores != [{"symbol": "CFM"}]:
                raise RuntimeError(f"confirmed bearer did not read exactly its own score: {status} {scores!r}")
            status, themes = rest(rest_port, "GET", "/invest_idea_themes?select=theme", confirmed_token)
            if status != 200 or themes != [{"theme": "cfm theme"}]:
                raise RuntimeError(f"confirmed bearer did not read exactly its own theme: {status} {themes!r}")

            status, write_error = rest(rest_port, "POST", "/invest_calls", confirmed_token, {
                "user_id": CONFIRMED,
                "symbol": "HACK",
                "asset_class": "equity",
                "stance": "hold",
                "size": {},
                "placement": {},
                "defaults_used": True,
                "fingerprint": "direct-write",
            })
            if status in (200, 201, 204):
                raise RuntimeError(f"confirmed bearer wrote a call verdict directly: {status} {write_error!r}")
            direct_count = psql_scalar(pg_port, "select count(*) from public.invest_calls where symbol='HACK'")
            if direct_count != "0":
                raise RuntimeError(f"direct call verdict write reached the database: {direct_count}")

            status, theme_error = rest(rest_port, "POST", "/invest_idea_themes", unconfirmed_token, {
                "user_id": UNCONFIRMED,
                "theme": "forbidden unconfirmed theme",
            })
            if status in (200, 201, 204):
                raise RuntimeError(f"unconfirmed bearer wrote an idea theme: {status} {theme_error!r}")
            theme_count = psql_scalar(pg_port, "select count(*) from public.invest_idea_themes where theme='forbidden unconfirmed theme'")
            if theme_count != "0":
                raise RuntimeError(f"unconfirmed idea theme write reached the database: {theme_count}")

            psql(pg_port, "-c", f"update auth.users set email='changed@example.ca' where id='{CHANGED}'")
            expect_empty(rest_port, changed_token, "stale internal-domain bearer after server email change")

            status, admin_calls = rest(rest_port, "GET", "/invest_calls?select=symbol", admin_token)
            if status != 200 or admin_calls != [{"symbol": "ADM"}]:
                raise RuntimeError(f"admin bearer did not keep its deliberate exception: {status} {admin_calls!r}")

            psql(pg_port, "-c", f"update public.invest_access set role='client' where user_id='{ADMIN}'")
            expect_empty(rest_port, admin_token, "demoted internal operator bearer")

            print(
                "internal-tier PostgREST passed: unconfirmed=empty confirmed=own "
                "direct_call_write=refused stale_jwt=empty admin=own demotion=empty"
            )
        finally:
            docker("rm", "-f", rest_name, check=False)
    finally:
        docker("rm", "-f", pg_name, check=False)


if __name__ == "__main__":
    main()
