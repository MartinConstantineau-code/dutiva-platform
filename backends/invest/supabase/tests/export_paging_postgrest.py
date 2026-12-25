#!/usr/bin/env python3
"""Disposable PostgreSQL/PostgREST evidence for Invest member-copy export paging.

The containers are loopback-only synthetic fixtures. They are not a Supabase
project, production deployment, production migration or member-data test.
"""

import json
import os
from pathlib import Path
import secrets
import shutil
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[4]
sys.path.insert(0, str(Path(__file__).resolve().parent))
import row_sync_postgrest as fixture  # noqa: E402

ROWS = 501
CAP = 500
WATCH_TARGET = "eeeeeeee-0000-4000-8000-000000000500"
MUTE_TARGET = "export-source-0500"
SNAPSHOT_TARGET = "EXP0500.TO"


def insert_fixture_sql() -> str:
    watch_values = []
    mute_values = []
    snapshot_values = []
    for index in range(ROWS):
        row_id = f"eeeeeeee-0000-4000-8000-{index:012d}"
        symbol = f"EXP{index:04d}.TO"
        watch_values.append(
            f"('{row_id}', '{fixture.USER_ID}', 'etf', '{symbol}')"
        )
        source = (
            "export-source-0499+/,"
            if index == ROWS - 2
            else f"export-source-{index:04d}"
        )
        mute_values.append(f"('{fixture.USER_ID}', '{source}')")
        snapshot_class = "other" if index == ROWS - 1 else "etf"
        snapshot_values.append(
            f"('{snapshot_class}', "
            f"'{symbol}', '{fixture.USER_ID}', {10 + index}, "
            "'2026-01-02T00:00:00Z', 'manual+,/')"
        )
    return "\n".join([
        "insert into public.invest_watchlist (id, user_id, asset_class, symbol) values",
        ",\n".join(watch_values) + ";",
        "insert into public.invest_news_source_mutes (user_id, source) values",
        ",\n".join(mute_values) + ";",
        "insert into public.invest_market_snapshots (asset_class, symbol, user_id, price, as_of, source) values",
        ",\n".join(snapshot_values) + ";",
    ])


def main() -> int:
    if not shutil.which("docker") or not shutil.which("psql") or not shutil.which("cargo"):
        raise RuntimeError("docker, psql and cargo are required")
    suffix = f"{os.getpid()}-{int(time.time())}"
    pg_name = f"invest-export-pages-pg-{suffix}"
    rest_name = f"invest-export-pages-rest-{suffix}"
    pg_port = fixture.free_port()
    rest_port = fixture.free_port()
    fixture.docker(
        "run", "--rm", "-d", "--name", pg_name,
        "-e", "POSTGRES_PASSWORD=postgres",
        "-p", f"127.0.0.1:{pg_port}:5432",
        fixture.POSTGRES_IMAGE,
    )
    server = None
    try:
        env = os.environ.copy()
        env["PGPASSWORD"] = "postgres"
        subprocess.run([
            "bash", str(ROOT / "tool/wait_postgres.sh"),
            "127.0.0.1", str(pg_port), "postgres", "postgres",
        ], check=True, env=env)
        fixture.psql(pg_port, "-f", ROOT / "backends/invest/supabase/tests/local_shims.sql")
        for migration in sorted((ROOT / "backends/invest/supabase/migrations").glob("*.sql")):
            fixture.psql(pg_port, "-f", migration)
        rest_password = secrets.token_urlsafe(18)
        seed_path = Path(f"/tmp/invest-export-pages-{os.getpid()}.sql")
        seed_path.write_text("\n".join([
            f"create role authenticator login password '{rest_password}' noinherit;",
            "grant anon, authenticated to authenticator;",
            f"insert into auth.users (id, email, email_confirmed_at) values ('{fixture.USER_ID}', 'row-sync@test.dev', now());",
            f"insert into public.invest_access (user_id, role, granted_by) values ('{fixture.USER_ID}', 'client', 'test');",
            insert_fixture_sql(),
        ]))
        try:
            fixture.psql(pg_port, "-f", seed_path)
        finally:
            seed_path.unlink(missing_ok=True)
        rest_uri = f"postgresql://authenticator:{rest_password}@127.0.0.1:{pg_port}/postgres"
        fixture.docker(
            "run", "--rm", "-d", "--name", rest_name, "--network", "host",
            "-e", f"PGRST_DB_URI={rest_uri}",
            "-e", "PGRST_DB_SCHEMAS=public",
            "-e", "PGRST_DB_ANON_ROLE=anon",
            "-e", f"PGRST_JWT_SECRET={fixture.JWT_SECRET}",
            "-e", f"PGRST_SERVER_PORT={rest_port}",
            "-e", f"PGRST_DB_MAX_ROWS={CAP}",
            fixture.POSTGREST_IMAGE,
        )
        fixture.wait_for_postgrest(rest_port)
        token = fixture.jwt(fixture.USER_ID, int(time.time()) + 3600)
        direct = {}
        targets = {
            "invest_watchlist": ("id", WATCH_TARGET),
            "invest_news_source_mutes": ("source", MUTE_TARGET),
            "invest_market_snapshots": ("symbol", SNAPSHOT_TARGET),
        }
        punctuation = {
            "invest_watchlist": (None, None),
            "invest_news_source_mutes": ("source", "export-source-0499+/,"),
            "invest_market_snapshots": ("source", "manual+,/"),
        }
        for table, order in (
            ("invest_watchlist", "id.asc"),
            ("invest_news_source_mutes", "source.asc"),
            ("invest_market_snapshots", "asset_class.asc,symbol.asc,source.asc"),
        ):
            status, rows = fixture.request(
                rest_port,
                token,
                "GET",
                f"{table}?select=*&user_id=eq.{fixture.USER_ID}&order={order}&limit=1000",
            )
            key, target = targets[table]
            punctuation_key, punctuation_value = punctuation[table]
            direct[table] = {
                "status": status,
                "rows": len(rows) if isinstance(rows, list) else None,
                "target_present": isinstance(rows, list) and any(row.get(key) == target for row in rows),
                "punctuation_present": punctuation_key is not None
                and isinstance(rows, list)
                and any(row.get(punctuation_key) == punctuation_value for row in rows),
            }
            wanted_punctuation = punctuation_key is None or direct[table]["punctuation_present"]
            if (
                status != 200
                or direct[table]["rows"] != CAP
                or direct[table]["target_present"]
                or not wanted_punctuation
            ):
                raise RuntimeError(f"direct capped {table} fixture invalid: {direct[table]!r}")
        print(f"export paging direct fixture: {json.dumps(direct, sort_keys=True)}")

        server = fixture.core_gateway(rest_port)
        result = fixture.run_core_example(
            "invest-export-probe",
            server.server_port,
            fixture.USER_ID,
            "row-sync@test.dev",
            "export-pages core",
            drop_first_row_sync=False,
        )
        print(f"invest core export paging probe: {json.dumps(result, sort_keys=True)}")
        expected = {
            "invest_watchlist": ROWS,
            "watchlist_target_present": True,
            "invest_news_source_mutes": ROWS,
            "mute_target_present": True,
            "invest_market_snapshots": ROWS,
            "snapshot_target_present": True,
            "sync": "complete",
        }
        actual = {key: result.get(key) for key in expected}
        if actual != expected:
            print(f"export paging boundary failure: wanted {expected}, got {actual}")
            return 1
        print("invest export paging probe passed")
        return 0
    finally:
        if server is not None:
            server.shutdown()
            server.server_close()
        fixture.docker("rm", "-f", rest_name, check=False)
        fixture.docker("rm", "-f", pg_name, check=False)


if __name__ == "__main__":
    raise SystemExit(main())
