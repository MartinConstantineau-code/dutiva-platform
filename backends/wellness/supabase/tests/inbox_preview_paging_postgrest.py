#!/usr/bin/env python3
"""Notes-inbox preview paging evidence through real PostgREST.

The PostgreSQL and PostgREST containers are disposable loopback-only fixtures.
They prove the authenticated transport path; they are not a Supabase project,
production deployment, production migration or member-data test.
"""
from __future__ import annotations

import json
import os
from datetime import datetime, timezone
from pathlib import Path
import secrets
import shutil
import subprocess
import tempfile
import threading
import time

import conversation_paging_postgrest as base

ROOT = base.ROOT
MIGRATIONS = base.MIGRATIONS
TESTS = base.TESTS
POSTGRES_IMAGE = base.POSTGRES_IMAGE
POSTGREST_IMAGE = base.POSTGREST_IMAGE
JWT_SECRET = base.JWT_SECRET
USER_ID = base.USER_ID
OTHER_USER_ID = base.OTHER_USER_ID
OTHER_TWO_ID = "00000000-0000-4000-8000-0000000000c4"
EMAIL = base.EMAIL
CAP = 40
FILLER_ROWS = 500
THREAD_ONE = "eeeeeeee-0000-4000-8000-0000000000b1"
THREAD_TWO = "eeeeeeee-0000-4000-8000-0000000000b2"
TARGET = "dddddddd-0000-4000-8000-000000000501"
TARGET_AT = "2026-12-20T01:00:00Z"
MIRA_THREAD_ONE = "cccccccc-0000-4000-8000-0000000000b1"
MIRA_THREAD_TWO = "cccccccc-0000-4000-8000-0000000000b2"
MIRA_TARGET = "bbbbbbbb-0000-4000-8000-000000000401"
MIRA_FILLER_ROWS = 400


def zulu(value: str) -> str:
    instant = datetime.fromisoformat(value.replace("Z", "+00:00"))
    return instant.astimezone(timezone.utc).isoformat().replace("+00:00", "Z")


def insert_fixture_rows(pg_port: int):
    base.psql(pg_port, "-c", f"""
insert into auth.users (id, email, email_confirmed_at, raw_user_meta_data) values
  ('{USER_ID}', '{EMAIL}', now(),
   '{{"adult_declared":true,"adult_declaration_version":"2026-12-10"}}'::jsonb),
  ('{OTHER_USER_ID}', 'other-inbox-preview@test.dev', now(),
   '{{"adult_declared":true,"adult_declaration_version":"2026-12-10"}}'::jsonb),
  ('{OTHER_TWO_ID}', 'second-inbox-preview@test.dev', now(),
   '{{"adult_declared":true,"adult_declaration_version":"2026-12-10"}}'::jsonb);
insert into public.community_note_threads (id, member_a, member_b, handle_a, handle_b) values
  ('{THREAD_ONE}', '{USER_ID}', '{OTHER_USER_ID}', 'mine', 'sam'),
  ('{THREAD_TWO}', '{USER_ID}', '{OTHER_TWO_ID}', 'mine', 'lee');
insert into public.portal_chat_threads (id, user_id, title, created_at) values
  ('{MIRA_THREAD_ONE}', '{USER_ID}', 'conversation', '2026-12-19T00:00:00Z'),
  ('{MIRA_THREAD_TWO}', '{USER_ID}', 'conversation', '2026-12-19T01:00:00Z');
""")
    rows = []
    for index in range(FILLER_ROWS):
        row_id = f"dddddddd-0000-4000-8000-{index:012x}"
        timestamp = f"2026-12-20T02:{index // 60:02d}:{index % 60:02d}Z"
        rows.append(
            f"('{row_id}', '{THREAD_ONE}', '{OTHER_USER_ID}', 'sam', 'Filler {index}', 'en', 'published', "
            f"'{timestamp}')"
        )
    rows.append(
        f"('{TARGET}', '{THREAD_TWO}', '{OTHER_TWO_ID}', 'lee', 'Latest in second thread', 'en', 'published', "
        f"'{TARGET_AT}')"
    )
    for start in range(0, len(rows), 100):
        base.psql(pg_port, "-c",
            "insert into public.community_note_messages "
            "(id, thread_id, author_id, handle_text, body, lang, status, created_at) values\n"
            + ",\n".join(rows[start:start + 100])
            + ";")
    mira_rows = []
    for index in range(MIRA_FILLER_ROWS):
        row_id = f"bbbbbbbb-0000-4000-8000-{index:012x}"
        timestamp = f"2026-12-20T02:{index // 60:02d}:{index % 60:02d}Z"
        mira_rows.append(
            f"('{row_id}', '{MIRA_THREAD_ONE}', '{USER_ID}', 'member', 'Mira filler {index}', "
            f"'{{}}'::jsonb, '{timestamp}')"
        )
    mira_rows.append(
        f"('{MIRA_TARGET}', '{MIRA_THREAD_TWO}', '{USER_ID}', 'mira', "
        f"'Latest in second Mira thread', '{{}}'::jsonb, '{TARGET_AT}')"
    )
    for start in range(0, len(mira_rows), 100):
        base.psql(pg_port, "-c",
            "insert into public.portal_chat_messages "
            "(id, thread_id, user_id, role, content, meta, created_at) values\n"
            + ",\n".join(mira_rows[start:start + 100])
            + ";")


def run_core_example(gateway_port: int):
    with tempfile.TemporaryDirectory(prefix="inbox-preview-paging-probe-") as core_dir:
        probe = base.run([
            "cargo", "run", "-q", "--manifest-path", ROOT / "Cargo.toml",
            "-p", "dutiva-core", "--example", "wellness-inbox-preview-paging-probe",
            "--features", "wellness", "--",
            Path(core_dir) / "core.db", f"http://127.0.0.1:{gateway_port}", EMAIL,
            base.jwt(USER_ID, int(time.time()) + 3600, EMAIL), THREAD_TWO, TARGET_AT,
        ])
    lines = [line for line in probe.stdout.splitlines() if line.strip()]
    try:
        return json.loads(lines[-1])
    except (IndexError, json.JSONDecodeError) as error:
        raise RuntimeError(f"inbox preview probe gave no result object\n{probe.stdout}") from error


def run_live_mira_test(gateway_port: int):
    env = os.environ.copy()
    env.update({
        "DUTIVA_LIVE_MIRA_BASE": f"http://127.0.0.1:{gateway_port}",
        "DUTIVA_LIVE_MIRA_EMAIL": EMAIL,
        "DUTIVA_LIVE_MIRA_TARGET_THREAD": MIRA_THREAD_TWO,
        "DUTIVA_LIVE_MIRA_TARGET_AT": TARGET_AT,
    })
    probe = base.run([
        "cargo", "test", "-q", "--manifest-path", ROOT / "Cargo.toml",
        "-p", "dutiva-core", "--features", "wellness", "--lib",
        "live_mira_inbox_preview_paging", "--", "--ignored", "--nocapture",
    ], env=env)
    marker = "mira_inbox_preview_probe: "
    for line in probe.stdout.splitlines():
        if line.startswith(marker):
            return json.loads(line[len(marker):])
    raise RuntimeError(f"live Mira probe gave no result object\n{probe.stdout}")


def main() -> int:
    for executable in ("docker", "psql", "cargo"):
        if not shutil.which(executable):
            raise RuntimeError(f"{executable} is required")
    suffix = f"{os.getpid()}-{int(time.time())}"
    pg_name = f"inbox-preview-pg-{suffix}"
    rest_name = f"inbox-preview-rest-{suffix}"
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
        with tempfile.TemporaryDirectory(prefix="inbox-preview-postgrest-sql-") as rewritten:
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
            "grant select on public.portal_chat_threads to authenticated;",
            "grant select on public.portal_chat_messages to authenticated;",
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
            inbox_path = (
                "/community_note_messages?select=id,thread_id,author_id,created_at"
                f"&thread_id=in.({THREAD_ONE},{THREAD_TWO})"
                "&order=created_at.desc,id.desc&limit=500"
            )
            status, rows = base.rest_rows(rest_port, token, inbox_path)
            direct = {
                "status": status,
                "rows": len(rows) if isinstance(rows, list) else None,
                "target_present": isinstance(rows, list) and any(row.get("id") == TARGET for row in rows),
                "error": None if isinstance(rows, list) else rows,
            }
            if status != 200 or direct["rows"] != CAP or direct["target_present"]:
                raise RuntimeError(f"direct capped inbox-preview fixture invalid: {direct!r}")
            print(f"inbox direct capped fixture: {json.dumps(direct, sort_keys=True)}")
            mira_path = (
                "/portal_chat_messages?select=id,thread_id,role,content,meta,created_at"
                f"&thread_id=in.({MIRA_THREAD_ONE},{MIRA_THREAD_TWO})"
                "&order=created_at.desc,id.desc&limit=400"
            )
            status, rows = base.rest_rows(rest_port, token, mira_path)
            mira_direct = {
                "status": status,
                "rows": len(rows) if isinstance(rows, list) else None,
                "target_present": isinstance(rows, list) and any(row.get("id") == MIRA_TARGET for row in rows),
                "error": None if isinstance(rows, list) else rows,
            }
            if status != 200 or mira_direct["rows"] != CAP or mira_direct["target_present"]:
                raise RuntimeError(f"direct capped Mira inbox-preview fixture invalid: {mira_direct!r}")
            print(f"mira inbox direct capped fixture: {json.dumps(mira_direct, sort_keys=True)}")

            base.CoreGateway.postgrest_port = rest_port
            gateway_port = base.free_port()
            gateway = base.http.server.ThreadingHTTPServer(("127.0.0.1", gateway_port), base.CoreGateway)
            thread = threading.Thread(target=gateway.serve_forever, daemon=True)
            thread.start()
            core = run_core_example(gateway_port)
            print(f"inbox preview core probe: {json.dumps(core, sort_keys=True)}")
            core["target_last_at"] = zulu(core["target_last_at"])
            expected = {
                "thread_count": 2,
                "target_thread_present": True,
                "target_last_at": TARGET_AT,
                "target_last_from_them": True,
            }
            if core != expected:
                print(f"inbox preview paging boundary failure: {core!r}")
                return 1
            print("notes inbox preview paging probe passed")

            mira = run_live_mira_test(gateway_port)
            print(f"mira inbox preview core probe: {json.dumps(mira, sort_keys=True)}")
            mira["target_last_at"] = zulu(mira["target_last_at"])
            mira_expected = {
                "thread_count": 2,
                "target_thread_present": True,
                "target_last_at": TARGET_AT,
                "target_preview": "Latest in second Mira thread",
                "target_preview_role": "mira",
            }
            if mira != mira_expected:
                print(f"Mira inbox preview paging boundary failure: {mira!r}")
                return 1
            print("inbox preview paging probes passed")
            return 0
        finally:
            if gateway is not None:
                gateway.shutdown()
                gateway.server_close()
            base.docker("rm", "-f", rest_name, check=False)
    finally:
        base.docker("rm", "-f", pg_name, check=False)


if __name__ == "__main__":
    raise SystemExit(main())
