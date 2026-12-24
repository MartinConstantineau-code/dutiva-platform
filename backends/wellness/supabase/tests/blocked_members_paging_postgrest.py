#!/usr/bin/env python3
"""Blocked-member paging evidence through real PostgREST.

The PostgreSQL and PostgREST containers are disposable loopback-only fixtures.
They prove the authenticated transport path; they are not a Supabase project,
production deployment, production migration or member-data test.
"""
from __future__ import annotations

import json
import os
from pathlib import Path
import secrets
import shutil
import subprocess
import tempfile
import threading
import time

import inbox_preview_paging_postgrest as inbox

base = inbox.base
ROOT = base.ROOT
MIGRATIONS = base.MIGRATIONS
TESTS = base.TESTS
POSTGRES_IMAGE = base.POSTGRES_IMAGE
POSTGREST_IMAGE = base.POSTGREST_IMAGE
JWT_SECRET = base.JWT_SECRET
USER_ID = base.USER_ID
EMAIL = base.EMAIL
CAP = inbox.CAP
BLOCK_TOTAL = CAP + 1
TARGET = "ffffffff-ffff-4fff-8fff-ffffffffffff"


def insert_fixture_rows(pg_port: int):
    blocked_ids = [f"00000000-0000-4000-8000-{index:012x}" for index in range(1, BLOCK_TOTAL)]
    blocked_ids.append(TARGET)
    user_rows = [
        f"('{USER_ID}', '{EMAIL}', now(), "
        "'{\"adult_declared\":true,\"adult_declaration_version\":\"2026-12-10\"}'::jsonb)"
    ]
    user_rows.extend(
        f"('{blocked}', 'blocked-{index}@test.dev', now(), "
        "'{\"adult_declared\":true,\"adult_declaration_version\":\"2026-12-10\"}'::jsonb)"
        for index, blocked in enumerate(blocked_ids, 1)
    )
    block_rows = []
    for index, blocked in enumerate(blocked_ids, 1):
        handle = "blocked-target" if blocked == TARGET else f"blocked-{index}"
        block_rows.append(f"('{USER_ID}', '{blocked}', '{handle}')")
    base.psql(pg_port, "-c", "insert into auth.users (id, email, email_confirmed_at, raw_user_meta_data) values\n" + ",\n".join(user_rows) + ";")
    base.psql(pg_port, "-c", "insert into public.community_note_blocks (blocker_id, blocked_id, blocked_handle) values\n" + ",\n".join(block_rows) + ";")


def run_core_probe(gateway_port: int):
    with tempfile.TemporaryDirectory(prefix="blocked-members-paging-probe-") as core_dir:
        probe = base.run([
            "cargo", "run", "-q", "--manifest-path", ROOT / "Cargo.toml",
            "-p", "dutiva-core", "--example", "wellness_blocked_members_paging_probe",
            "--features", "wellness", "--",
            Path(core_dir) / "core.db", f"http://127.0.0.1:{gateway_port}", EMAIL,
            base.jwt(USER_ID, int(time.time()) + 3600, EMAIL), TARGET,
        ])
    lines = [line for line in probe.stdout.splitlines() if line.strip()]
    try:
        return json.loads(lines[-1])
    except (IndexError, json.JSONDecodeError) as error:
        raise RuntimeError(f"blocked-member probe gave no result object\n{probe.stdout}") from error


def direct_blocked_list(rest_port: int, token: str):
    status, rows = base.rest_rows(
        rest_port,
        token,
        f"/community_note_blocks?select=blocked_id,blocked_handle&blocker_id=eq.{USER_ID}&order=blocked_id.asc&limit=500",
    )
    return {
        "status": status,
        "rows": len(rows) if isinstance(rows, list) else None,
        "target_present": isinstance(rows, list) and any(row.get("blocked_id") == TARGET for row in rows),
        "error": None if isinstance(rows, list) else rows,
    }


def main() -> int:
    for executable in ("docker", "psql", "cargo"):
        if not shutil.which(executable):
            raise RuntimeError(f"{executable} is required")
    suffix = f"{os.getpid()}-{int(time.time())}"
    pg_name = f"blocked-pg-{suffix}"
    rest_name = f"blocked-rest-{suffix}"
    pg_port = base.free_port()
    rest_port = base.free_port()
    base.docker(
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
        base.psql(pg_port, "-f", TESTS / "local_shims.sql")
        with tempfile.TemporaryDirectory(prefix="blocked-postgrest-sql-") as rewritten:
            rewrite_dir = Path(rewritten)
            for migration in sorted(MIGRATIONS.glob("*.sql")):
                target = rewrite_dir / migration.name
                target.write_text(base.local_rewrite(migration.read_text()), encoding="utf-8")
                base.psql(pg_port, "-f", target)
        print("Wellness migration replay passed", flush=True)
        insert_fixture_rows(pg_port)
        rest_password = secrets.token_urlsafe(18)
        base.psql(pg_port, "-c", "\n".join([
            f"create role authenticator login password '{rest_password}' noinherit;",
            "grant anon, authenticated to authenticator;",
            "grant select on public.community_note_requests to authenticated;",
            "grant select on public.community_note_threads to authenticated;",
            "grant select on public.community_note_blocks to authenticated;",
            "grant select on public.community_note_messages to authenticated;",
        ]))
        rest_uri = f"postgresql://authenticator:{rest_password}@127.0.0.1:{pg_port}/postgres"
        base.docker(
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
            base.wait_for_postgrest(rest_port)
            token = base.jwt(USER_ID, int(time.time()) + 3600, EMAIL)
            direct = direct_blocked_list(rest_port, token)
            if direct["status"] != 200 or direct["rows"] != CAP or direct["target_present"]:
                raise RuntimeError(f"direct capped blocked-member fixture invalid: {direct!r}")
            print(f"blocked-member direct capped fixture: {json.dumps(direct, sort_keys=True)}")

            base.CoreGateway.postgrest_port = rest_port
            gateway_port = base.free_port()
            gateway = base.http.server.ThreadingHTTPServer(("127.0.0.1", gateway_port), base.CoreGateway)
            thread = threading.Thread(target=gateway.serve_forever, daemon=True)
            thread.start()
            probe = run_core_probe(gateway_port)
            print(f"blocked-member core probe: {json.dumps(probe, sort_keys=True)}")
            expected = {
                "blocked_count": BLOCK_TOTAL,
                "target_present": True,
                "target_handle": "blocked-target",
            }
            if probe != expected:
                raise RuntimeError(f"blocked-member core probe mismatch: {probe!r} != {expected!r}")
            print("blocked-member paging PostgreSQL/PostgREST integration passed", flush=True)
        finally:
            base.docker("rm", "-f", rest_name, check=False)
    finally:
        if gateway is not None:
            gateway.shutdown()
            gateway.server_close()
        base.docker("rm", "-f", pg_name, check=False)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
