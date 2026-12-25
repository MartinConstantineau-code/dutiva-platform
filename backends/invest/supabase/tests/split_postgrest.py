#!/usr/bin/env python3
"""Atomic Invest split RPC evidence through real PostgREST.

The PostgreSQL and PostgREST containers are disposable loopback-only fixtures.
They prove the service-role transport path and authenticated caller refusal;
they are not a Supabase project, production deployment, production migration
or member-data test.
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
USER_ID = "68686868-6868-4868-8868-686868686868"
SPLIT_ACCOUNT = "68686868-0000-4000-8000-0000000000b1"
SPLIT_OP = "68686868-0000-4000-8000-0000000000b2"
SPLIT_INVALID_OP = "68686868-0000-4000-8000-0000000000b3"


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


def jwt(sub: str, expires_at: int, role: str) -> str:
    def part(value) -> str:
        raw = json.dumps(value, separators=(",", ":")).encode()
        return base64.urlsafe_b64encode(raw).decode().rstrip("=")

    header = part({"alg": "HS256", "typ": "JWT"})
    claims = part({
        "iss": "supabase-demo",
        "role": role,
        "sub": sub,
        "email": "split@test.dev",
        "iat": expires_at - 7200,
        "exp": expires_at,
    })
    signed = f"{header}.{claims}".encode()
    signature = base64.urlsafe_b64encode(
        hmac.new(JWT_SECRET.encode(), signed, hashlib.sha256).digest()
    ).decode().rstrip("=")
    return f"{header}.{claims}.{signature}"


def request(port: int, token: str, payload: dict):
    body = json.dumps(payload, separators=(",", ":")).encode()
    req = urllib.request.Request(
        f"http://127.0.0.1:{port}/rpc/invest_apply_split",
        data=body,
        method="POST",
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


def main():
    if not shutil.which("docker"):
        raise RuntimeError("docker is required for the disposable PostgreSQL/PostgREST containers")
    if not shutil.which("psql"):
        raise RuntimeError("psql is required for the disposable PostgreSQL fixture")

    suffix = f"{os.getpid()}-{int(time.time())}"
    pg_name = f"invest-split-pg-{suffix}"
    rest_name = f"invest-split-rest-{suffix}"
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
            "grant anon, authenticated, service_role to authenticator;",
            f"insert into auth.users (id, email, email_confirmed_at) values ('{USER_ID}', 'split@test.dev', now());",
            f"insert into public.invest_access (user_id, role, granted_by) values ('{USER_ID}', 'client', 'test');",
            "insert into public.invest_accounts (id, user_id, name, kind, base_currency, cash_balance) values "
            f"('{SPLIT_ACCOUNT}', '{USER_ID}', 'split postgrest probe', 'paper', 'CAD', 0);",
            "insert into public.invest_positions (user_id, account_id, asset_class, symbol, quantity, avg_cost, currency) values "
            f"('{USER_ID}', '{SPLIT_ACCOUNT}', 'etf', 'SPLITPOST.TO', 10, 100, 'CAD');",
        ]))
        rest_uri = f"postgresql://authenticator:{rest_password}@127.0.0.1:{pg_port}/postgres"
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
            now = int(time.time()) + 3600
            member_token = jwt(USER_ID, now, "authenticated")
            service_token = jwt(USER_ID, now, "service_role")
            payload = {
                "p_user": USER_ID,
                "p_account": SPLIT_ACCOUNT,
                "p_asset_class": None,
                "p_symbol": "SPLITPOST.TO",
                "p_ratio": "3",
                "p_op": SPLIT_OP,
            }

            member_result = request(rest_port, member_token, payload)
            if member_result[0] != 403 or "permission denied" not in json.dumps(member_result[1]):
                raise RuntimeError(f"authenticated caller was not refused by the split RPC boundary: {member_result!r}")
            unchanged = psql_scalar(
                pg_port,
                "select quantity::text from public.invest_positions "
                f"where account_id = '{SPLIT_ACCOUNT}' and symbol = 'SPLITPOST.TO'",
            )
            if unchanged != "10":
                raise RuntimeError(f"authenticated refusal changed the position: {unchanged}")

            first = request(rest_port, service_token, payload)
            expected_first = [{
                "split_quantity": "30",
                "split_avg_cost": "33.3333333333333333333333333333",
                "replayed": False,
            }]
            if first[0] != 200 or first[1] != expected_first:
                raise RuntimeError(f"service split RPC failed through PostgREST: {first!r}")
            replay = request(rest_port, service_token, payload)
            expected_replay = [{
                "split_quantity": "30",
                "split_avg_cost": "33.3333333333333333333333333333",
                "replayed": True,
            }]
            if replay[0] != 200 or replay[1] != expected_replay:
                raise RuntimeError(f"service split exact retry failed through PostgREST: {replay!r}")
            quantity = psql_scalar(
                pg_port,
                "select quantity::text from public.invest_positions "
                f"where account_id = '{SPLIT_ACCOUNT}' and symbol = 'SPLITPOST.TO'",
            )
            if quantity != "30.0000000000000000000000000000":
                raise RuntimeError(f"split exact retry wrote twice through PostgREST: {quantity}")

            invalid = request(rest_port, service_token, {
                **payload,
                "p_ratio": "1.00000000000000000000000000001",
                "p_op": SPLIT_INVALID_OP,
            })
            if invalid[0] != 400 or "invalid_ratio" not in json.dumps(invalid[1]):
                raise RuntimeError(f"over-precision ratio was not stable through PostgREST: {invalid!r}")
            print(
                "invest split PostgREST passed: authenticated refusal, "
                "service exact arithmetic/replay, and stable invalid_ratio"
            )
        finally:
            docker("rm", "-f", rest_name, check=False)
    finally:
        docker("rm", "-f", pg_name, check=False)


if __name__ == "__main__":
    main()
