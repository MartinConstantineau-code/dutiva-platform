#!/usr/bin/env python3
"""Conversation thread-list paging evidence through real PostgREST.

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
THREAD_TOTAL = CAP + 1
NOTE_TARGET = "eeeeeeee-0000-4000-8000-000000000000"
MIRA_TARGET = "cccccccc-0000-4000-8000-000000000000"
TARGET_AT = inbox.TARGET_AT


def insert_fixture_rows(pg_port: int):
    other_ids = [f"ffffffff-0000-4000-8000-{index:012x}" for index in range(1, THREAD_TOTAL)]
    user_rows = [
        f"('{USER_ID}', '{EMAIL}', now(), "
        "'{\"adult_declared\":true,\"adult_declaration_version\":\"2026-12-10\"}'::jsonb)"
    ]
    user_rows.extend(
        f"('{other}', 'thread-list-{index}@test.dev', now(), "
        "'{\"adult_declared\":true,\"adult_declaration_version\":\"2026-12-10\"}'::jsonb)"
        for index, other in enumerate(other_ids, 1)
    )
    note_threads = [
        f"('{NOTE_TARGET}', '{USER_ID}', 'ffffffff-0000-4000-8000-000000000001', 'mine', 'sam', "
        "'2026-12-19T00:00:00Z')"
    ]
    # Index zero is the target's partner; fillers use every partner, including
    # that one only once because pair uniqueness is per member pair.
    note_threads = []
    for index in range(THREAD_TOTAL):
        thread_id = NOTE_TARGET if index == 0 else f"eeeeeeee-0000-4000-8000-{index:012x}"
        other = other_ids[min(index, len(other_ids) - 1)] if index else "ffffffff-0000-4000-8000-000000000001"
        if index == 0:
            other = other_ids[0]
        elif index == 1:
            # The target already uses partner one; use the final generated id
            # for this filler and keep every later pair distinct.
            other = f"ffffffff-0000-4000-8000-{THREAD_TOTAL:012x}"
            user_rows.append(
                f"('{other}', 'thread-list-extra@test.dev', now(), "
                "'{\"adult_declared\":true,\"adult_declaration_version\":\"2026-12-10\"}'::jsonb)"
            )
        else:
            other = other_ids[index - 1]
        minute = index
        note_threads.append(
            f"('{thread_id}', '{USER_ID}', '{other}', 'mine', 'sam', '2026-12-19T00:{minute:02d}:00Z')"
        )
    mira_threads = []
    for index in range(THREAD_TOTAL):
        thread_id = MIRA_TARGET if index == 0 else f"cccccccc-0000-4000-8000-{index:012x}"
        mira_threads.append(
            f"('{thread_id}', '{USER_ID}', 'conversation', '2026-12-19T00:{index:02d}:00Z')"
        )
    base.psql(pg_port, "-c", "insert into auth.users (id, email, email_confirmed_at, raw_user_meta_data) values\n" + ",\n".join(user_rows) + ";")
    base.psql(pg_port, "-c", "insert into public.community_note_threads (id, member_a, member_b, handle_a, handle_b, created_at) values\n" + ",\n".join(note_threads) + ";")
    base.psql(pg_port, "-c", "insert into public.portal_chat_threads (id, user_id, title, created_at) values\n" + ",\n".join(mira_threads) + ";")
    base.psql(pg_port, "-c", f"""
insert into public.community_note_messages
  (id, thread_id, author_id, handle_text, body, lang, status, created_at) values
  ('dddddddd-0000-4000-8000-000000000000', '{NOTE_TARGET}', 'ffffffff-0000-4000-8000-000000000001',
   'sam', 'Latest in the oldest note thread', 'en', 'published', '{TARGET_AT}');
insert into public.portal_chat_messages
  (id, thread_id, user_id, role, content, meta, created_at) values
  ('bbbbbbbb-0000-4000-8000-000000000000', '{MIRA_TARGET}', '{USER_ID}', 'mira',
   'Latest in the oldest Mira thread', '{{}}'::jsonb, '{TARGET_AT}');
""")


def run_core_example(gateway_port: int):
    with tempfile.TemporaryDirectory(prefix="thread-list-paging-probe-") as core_dir:
        probe = base.run([
            "cargo", "run", "-q", "--manifest-path", ROOT / "Cargo.toml",
            "-p", "dutiva-core", "--example", "wellness-inbox-preview-paging-probe",
            "--features", "wellness", "--",
            Path(core_dir) / "core.db", f"http://127.0.0.1:{gateway_port}", EMAIL,
            base.jwt(USER_ID, int(time.time()) + 3600, EMAIL), NOTE_TARGET, TARGET_AT,
        ])
    lines = [line for line in probe.stdout.splitlines() if line.strip()]
    try:
        return json.loads(lines[-1])
    except (IndexError, json.JSONDecodeError) as error:
        raise RuntimeError(f"thread-list probe gave no result object\n{probe.stdout}") from error


def run_live_mira_test(gateway_port: int):
    env = os.environ.copy()
    env.update({
        "DUTIVA_LIVE_MIRA_BASE": f"http://127.0.0.1:{gateway_port}",
        "DUTIVA_LIVE_MIRA_EMAIL": EMAIL,
        "DUTIVA_LIVE_MIRA_TARGET_THREAD": MIRA_TARGET,
        "DUTIVA_LIVE_MIRA_TARGET_AT": TARGET_AT,
    })
    probe = base.run([
        "cargo", "test", "-q", "--manifest-path", ROOT / "Cargo.toml",
        "-p", "dutiva-core", "--features", "wellness", "--lib",
        "live_mira_inbox_preview_paging", "--", "--ignored", "--nocapture",
    ], env=env, check=False)
    if probe.returncode != 0:
        raise RuntimeError(
            f"live Mira thread-list probe rc{probe.returncode}\n{probe.stdout[-4000:]}"
        )
    marker = "mira_inbox_preview_probe: "
    for line in probe.stdout.splitlines():
        if line.startswith(marker):
            return json.loads(line[len(marker):])
    raise RuntimeError(f"live Mira thread-list probe gave no result object\n{probe.stdout}")


def direct_thread_list(rest_port: int, token: str, table: str, target: str):
    select = "id,member_a,member_b,handle_a,handle_b" if table == "community_note_threads" else "id,title,created_at"
    status, rows = base.rest_rows(
        rest_port,
        token,
        f"/{table}?select={select}&order=created_at.desc",
    )
    return {
        "status": status,
        "rows": len(rows) if isinstance(rows, list) else None,
        "target_present": isinstance(rows, list) and any(row.get("id") == target for row in rows),
        "error": None if isinstance(rows, list) else rows,
    }


def main() -> int:
    for executable in ("docker", "psql", "cargo"):
        if not shutil.which(executable):
            raise RuntimeError(f"{executable} is required")
    suffix = f"{os.getpid()}-{int(time.time())}"
    pg_name = f"thread-list-pg-{suffix}"
    rest_name = f"thread-list-rest-{suffix}"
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
        with tempfile.TemporaryDirectory(prefix="thread-list-postgrest-sql-") as rewritten:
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
            note_direct = direct_thread_list(rest_port, token, "community_note_threads", NOTE_TARGET)
            if note_direct["status"] != 200 or note_direct["rows"] != CAP or note_direct["target_present"]:
                raise RuntimeError(f"direct capped note-thread fixture invalid: {note_direct!r}")
            print(f"note thread direct capped fixture: {json.dumps(note_direct, sort_keys=True)}")
            mira_direct = direct_thread_list(rest_port, token, "portal_chat_threads", MIRA_TARGET)
            if mira_direct["status"] != 200 or mira_direct["rows"] != CAP or mira_direct["target_present"]:
                raise RuntimeError(f"direct capped Mira-thread fixture invalid: {mira_direct!r}")
            print(f"mira thread direct capped fixture: {json.dumps(mira_direct, sort_keys=True)}")

            base.CoreGateway.postgrest_port = rest_port
            gateway_port = base.free_port()
            gateway = base.http.server.ThreadingHTTPServer(("127.0.0.1", gateway_port), base.CoreGateway)
            thread = threading.Thread(target=gateway.serve_forever, daemon=True)
            thread.start()
            failures = []
            try:
                core = run_core_example(gateway_port)
                print(f"note thread-list core probe: {json.dumps(core, sort_keys=True)}")
                core["target_last_at"] = inbox.zulu(core["target_last_at"]) if core["target_last_at"] is not None else None
                expected = {
                    "thread_count": THREAD_TOTAL,
                    "target_thread_present": True,
                    "target_last_at": TARGET_AT,
                    "target_last_from_them": True,
                }
                if core != expected:
                    failures.append(f"note thread-list core probe mismatch: {core!r} != {expected!r}")
            except RuntimeError as error:
                print(f"note thread-list core probe failed: {error}")
                failures.append(f"note thread-list core probe failed: {error}")
            try:
                mira = run_live_mira_test(gateway_port)
                print(f"mira thread-list core probe: {json.dumps(mira, sort_keys=True)}")
                mira["target_last_at"] = inbox.zulu(mira["target_last_at"]) if mira["target_last_at"] is not None else None
                expected_mira = {
                    "thread_count": THREAD_TOTAL,
                    "target_thread_present": True,
                    "target_last_at": TARGET_AT,
                    "target_preview": "Latest in the oldest Mira thread",
                    "target_preview_role": "mira",
                }
                if mira != expected_mira:
                    failures.append(f"Mira thread-list core probe mismatch: {mira!r} != {expected_mira!r}")
            except RuntimeError as error:
                print(f"Mira thread-list core probe failed: {error}")
                failures.append(f"Mira thread-list core probe failed: {error}")
            if failures:
                raise RuntimeError("\n".join(failures))
            print("thread-list paging PostgreSQL/PostgREST integration passed", flush=True)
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
