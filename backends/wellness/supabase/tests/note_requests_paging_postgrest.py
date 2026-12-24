#!/usr/bin/env python3
"""Private-note request paging evidence through real PostgREST.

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
REQUEST_TOTAL = CAP + 1
TARGET = "dddddddd-0000-4000-8000-000000000000"


def insert_fixture_rows(pg_port: int):
    request_ids = [TARGET] + [f"dddddddd-0000-4000-8000-{index:012x}" for index in range(1, REQUEST_TOTAL)]
    sender_ids = [f"11111111-0000-4000-8000-{index + 0xb0:012x}" for index in range(1, REQUEST_TOTAL + 1)]
    user_rows = [
        f"('{USER_ID}', '{EMAIL}', now(), "
        "'{\"adult_declared\":true,\"adult_declaration_version\":\"2026-12-10\"}'::jsonb)"
    ]
    user_rows.extend(
        f"('{sender}', 'request-sender-{index}@test.dev', now(), "
        "'{\"adult_declared\":true,\"adult_declaration_version\":\"2026-12-10\"}'::jsonb)"
        for index, sender in enumerate(sender_ids, 1)
    )
    base.psql(pg_port, "-c", "insert into auth.users (id, email, email_confirmed_at, raw_user_meta_data) values\n" + ",\n".join(user_rows) + ";")
    rows = []
    for index, request_id in enumerate(request_ids):
        body = "target request" if request_id == TARGET else f"request {index}"
        created = "2026-12-18T23:00:00+00" if request_id == TARGET else f"2026-12-19T00:{index - 1:02}:00+00"
        rows.append(
            f"('{request_id}', '{sender_ids[index]}', '{USER_ID}', 'sam', '{body}', "
            f"'pending', 'hash-{index}', 1, '{created}')"
        )
    base.psql(pg_port, "-c", "insert into public.community_note_requests (id, sender_id, recipient_id, sender_handle, body, status, content_hash, policy_version, created_at) values\n" + ",\n".join(rows) + ";")


def run_core_probe(gateway_port: int):
    with tempfile.TemporaryDirectory(prefix="note-requests-paging-probe-") as core_dir:
        probe = base.run([
            "cargo", "run", "-q", "--manifest-path", ROOT / "Cargo.toml",
            "-p", "dutiva-core", "--example", "wellness_note_requests_paging_probe",
            "--features", "wellness", "--",
            Path(core_dir) / "core.db", f"http://127.0.0.1:{gateway_port}", EMAIL,
            base.jwt(USER_ID, int(time.time()) + 3600, EMAIL), TARGET,
        ])
    lines = [line for line in probe.stdout.splitlines() if line.strip()]
    try:
        return json.loads(lines[-1])
    except (IndexError, json.JSONDecodeError) as error:
        raise RuntimeError(f"note-request probe gave no result object\n{probe.stdout}") from error


def direct_request_list(rest_port: int, token: str):
    status, rows = base.rest_rows(
        rest_port,
        token,
        f"/community_note_requests?select=id,sender_id,recipient_id,sender_handle,body,status,thread_id,created_at,media_path&recipient_id=eq.{USER_ID}&order=created_at.desc,id.desc&limit=500",
    )
    return {
        "status": status,
        "rows": len(rows) if isinstance(rows, list) else None,
        "target_present": isinstance(rows, list) and any(row.get("id") == TARGET for row in rows),
        "error": None if isinstance(rows, list) else rows,
    }


def main() -> int:
    for executable in ("docker", "psql", "cargo"):
        if not shutil.which(executable):
            raise RuntimeError(f"{executable} is required")
    suffix = f"{os.getpid()}-{int(time.time())}"
    pg_name = f"request-pg-{suffix}"
    rest_name = f"request-rest-{suffix}"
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
        with tempfile.TemporaryDirectory(prefix="request-postgrest-sql-") as rewritten:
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
            direct = direct_request_list(rest_port, token)
            if direct["status"] != 200 or direct["rows"] != CAP or direct["target_present"]:
                raise RuntimeError(f"direct capped note-request fixture invalid: {direct!r}")
            print(f"note-request direct capped fixture: {json.dumps(direct, sort_keys=True)}")

            base.CoreGateway.postgrest_port = rest_port
            gateway_port = base.free_port()
            gateway = base.http.server.ThreadingHTTPServer(("127.0.0.1", gateway_port), base.CoreGateway)
            thread = threading.Thread(target=gateway.serve_forever, daemon=True)
            thread.start()
            probe = run_core_probe(gateway_port)
            print(f"note-request core probe: {json.dumps(probe, sort_keys=True)}")
            expected = {
                "incoming_count": REQUEST_TOTAL,
                "target_present": True,
                "target_body": "target request",
            }
            if probe != expected:
                raise RuntimeError(f"note-request core probe mismatch: {probe!r} != {expected!r}")
            print("note-request paging PostgreSQL/PostgREST integration passed", flush=True)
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
