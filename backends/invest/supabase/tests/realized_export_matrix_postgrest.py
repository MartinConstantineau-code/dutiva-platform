#!/usr/bin/env python3
"""Fill-count-matrix evidence for Invest's realized export through real PostgREST.

Members holding exactly 0, 1, 500, 1000 and 2001 in-year sell fills each
receive exactly their own fills through the single-JSON snapshot RPC, with
exact decimal text on the first and last rows. The database and PostgREST
containers are disposable loopback-only fixtures with synthetic rows; they
are not a Supabase project, production deployment or member-data test.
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
COUNTS = [0, 1, 500, 1000, 2001]
MEMBERS = {
    count: f"66666666-6666-4666-8666-{count:012d}" for count in COUNTS
}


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
        "email": "export-matrix@test.dev",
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
        with urllib.request.urlopen(request, timeout=30) as response:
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


def seed_sql() -> str:
    statements = []
    for count, user in MEMBERS.items():
        statements.append(
            f"insert into auth.users (id, email, email_confirmed_at) values "
            f"('{user}', 'export-matrix-{count}@test.dev', now());"
        )
        statements.append(
            f"insert into public.invest_access (user_id, role, granted_by) "
            f"values ('{user}', 'client', 'test');"
        )
        if count == 0:
            continue
        # Distinct exact decimal quantities per row (1.50000000 + i micro-units
        # in the eighth decimal place), minute-spaced through January 2026.
        statements.append(
            "insert into public.invest_order_fills "
            "(user_id, side, quantity, price, currency, avg_cost_at_fill, filled_at) "
            "select "
            f"'{user}', 'sell', "
            "(1.5 + (generate_series * 0.00000001))::text::numeric, "
            "40.125, 'USD', 30.00, "
            "('2026-01-02T00:00:00Z'::timestamptz + (generate_series || ' minutes')::interval) "
            f"from generate_series(0, {count - 1});"
        )
        # Noise rows that must never count: a buy and an out-of-year sale.
        statements.append(
            "insert into public.invest_order_fills "
            "(user_id, side, quantity, price, currency, avg_cost_at_fill, filled_at) values "
            f"('{user}', 'buy', 1, 10, 'USD', 9, '2026-03-01T10:00:00Z'), "
            f"('{user}', 'sell', 1, 10, 'USD', 9, '2024-03-01T10:00:00Z');"
        )
    return "\n".join(statements)


def main():
    if not shutil.which("docker"):
        raise RuntimeError("docker is required for the disposable PostgreSQL/PostgREST containers")
    if not shutil.which("psql"):
        raise RuntimeError("psql is required for the disposable PostgreSQL fixture")

    suffix = f"{os.getpid()}-{int(time.time())}"
    pg_name = f"invest-export-matrix-pg-{suffix}"
    rest_name = f"invest-export-matrix-rest-{suffix}"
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
            seed_sql(),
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
            summary = []
            for count in COUNTS:
                user = MEMBERS[count]
                status, body = rpc(rest_port, jwt(user, now + 3600))
                if status != 200 or not isinstance(body, list):
                    raise RuntimeError(f"count {count}: export failed {status} {str(body)[:300]!r}")
                sells = [row for row in body if row.get("side") == "sell"]
                if len(sells) != count:
                    raise RuntimeError(
                        f"count {count}: expected {count} in-year sales, received {len(sells)} "
                        f"(total rows {len(body)})"
                    )
                if count:
                    first_quantity = f"1.{50000000:08d}"
                    last_quantity = f"1.{50000000 + count - 1:08d}"
                    quantities = sorted(row["quantity"] for row in sells)
                    if quantities[0] != first_quantity or quantities[-1] != last_quantity:
                        raise RuntimeError(
                            f"count {count}: decimal text lost at the boundary "
                            f"({quantities[0]!r}..{quantities[-1]!r})"
                        )
                    if any(row.get("currency") != "USD" for row in sells):
                        raise RuntimeError(f"count {count}: a row lost its currency")
                summary.append(f"{count}={len(sells)}")
            print(
                "realized export fill-count matrix passed through real PostgREST: "
                + " ".join(summary)
            )
        finally:
            docker("stop", rest_name, check=False)
    finally:
        docker("stop", pg_name, check=False)


if __name__ == "__main__":
    main()
