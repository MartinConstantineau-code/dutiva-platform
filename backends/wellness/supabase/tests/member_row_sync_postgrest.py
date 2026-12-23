#!/usr/bin/env python3
"""Concurrent member-row sync evidence through real PostgREST.

The PostgreSQL and PostgREST containers are disposable loopback-only fixtures.
They prove the authenticated transport path; they are not a Supabase project,
production deployment, production migration or member-data test.
"""
from __future__ import annotations

import base64
import concurrent.futures
import hashlib
import hmac
import http.server
import json
import os
from pathlib import Path
import re
import secrets
import shutil
import socket
import subprocess
import tempfile
import threading
import time
import urllib.error
import urllib.request

ROOT = Path(__file__).resolve().parents[4]
MIGRATIONS = ROOT / "backends/wellness/supabase/migrations"
TESTS = ROOT / "backends/wellness/supabase/tests"
POSTGRES_IMAGE = "postgres:18"
POSTGREST_IMAGE = "postgrest/postgrest:v14.1"
JWT_SECRET = secrets.token_urlsafe(48)
USER_ID = "00000000-0000-4000-8000-0000000000c1"
OP_SAME = "10000000-0000-4000-8000-0000000003a1"
ROW_SAME = "00000000-0000-4000-8000-000000000311"
OP_A = "10000000-0000-4000-8000-0000000003a2"
OP_B = "10000000-0000-4000-8000-0000000003b2"
ROW_DISTINCT = "00000000-0000-4000-8000-000000000312"
OP_DELETE = "10000000-0000-4000-8000-0000000003a3"
OP_UPDATE = "10000000-0000-4000-8000-0000000003b3"
ROW_DELETE = "00000000-0000-4000-8000-000000000313"
OP_RECORD_DELETE = "10000000-0000-4000-8000-0000000003c3"
OP_RECORD_UPDATE = "10000000-0000-4000-8000-0000000003d3"
ROW_RECORD = "00000000-0000-4000-8000-000000000413"
OP_RECORD_COND_CREATE = "10000000-0000-4000-8000-0000000003a7"
OP_RECORD_COND_UPDATE = "10000000-0000-4000-8000-0000000003b7"
OP_RECORD_COND_STALE_UPDATE = "10000000-0000-4000-8000-0000000003c7"
OP_RECORD_COND_UNKNOWN_BASE = "10000000-0000-4000-8000-0000000003d7"
OP_RECORD_COND_STALE_DELETE = "10000000-0000-4000-8000-0000000003e7"
OP_RECORD_COND_DELETE = "10000000-0000-4000-8000-0000000003f7"
ROW_RECORD_COND = "00000000-0000-4000-8000-000000000414"
OP_RECORD_CROSS_CREATE = "10000000-0000-4000-8000-0000000003a8"
OP_RECORD_CROSS_UPDATE = "10000000-0000-4000-8000-0000000003b8"
ROW_RECORD_CROSS = "00000000-0000-4000-8000-000000000415"
OP_GUIDE_COND_CREATE = "10000000-0000-4000-8000-0000000003a9"
OP_GUIDE_COND_UPDATE = "10000000-0000-4000-8000-0000000003b9"
OP_GUIDE_COND_STALE = "10000000-0000-4000-8000-0000000003c9"
OP_GUIDE_COND_ARCHIVE = "10000000-0000-4000-8000-0000000003d9"
OP_GUIDE_CROSS_CREATE = "10000000-0000-4000-8000-0000000003e9"
OP_GUIDE_CROSS_UPDATE = "10000000-0000-4000-8000-0000000003f9"
ROW_GUIDE_COND = "00000000-0000-4000-8000-000000000416"
ROW_GUIDE_CROSS = "00000000-0000-4000-8000-000000000417"
OP_GUIDE_SECTION_CREATE = "10000000-0000-4000-8000-0000000003aa"
OP_GUIDE_SECTION_UPDATE = "10000000-0000-4000-8000-0000000003ba"
OP_GUIDE_SECTION_STALE = "10000000-0000-4000-8000-0000000003ca"
OP_GUIDE_SECTION_CROSS_CREATE = "10000000-0000-4000-8000-0000000003da"
OP_GUIDE_SECTION_CROSS_UPDATE = "10000000-0000-4000-8000-0000000003ea"
OP_GUIDE_COND_UNKNOWN = "10000000-0000-4000-8000-0000000003fa"
OP_GUIDE_SECTION_UNKNOWN = "10000000-0000-4000-8000-0000000003ab"
OP_GUIDE_LEGACY_CONFLICT_CREATE = "10000000-0000-4000-8000-0000000003bb"
OP_GUIDE_LEGACY_CONFLICT_FIRST = "10000000-0000-4000-8000-0000000003cb"
OP_GUIDE_LEGACY_CONFLICT_STALE = "10000000-0000-4000-8000-0000000003db"
OP_GUIDE_RACE_A = "10000000-0000-4000-8000-0000000003eb"
OP_GUIDE_RACE_B = "10000000-0000-4000-8000-0000000003fb"
ROW_GUIDE_LEGACY_CONFLICT = "00000000-0000-4000-8000-000000000418"
OP_HABIT_COND_CREATE = "10000000-0000-4000-8000-0000000004a9"
OP_HABIT_COND_UPDATE = "10000000-0000-4000-8000-0000000004b9"
OP_HABIT_COND_STALE = "10000000-0000-4000-8000-0000000004c9"
OP_HABIT_COND_ARCHIVE = "10000000-0000-4000-8000-0000000004d9"
OP_HABIT_COND_UNKNOWN = "10000000-0000-4000-8000-0000000004e9"
OP_HABIT_RACE_A = "10000000-0000-4000-8000-0000000004f9"
OP_HABIT_RACE_B = "10000000-0000-4000-8000-0000000004aa"
OP_HABIT_CROSS_CREATE = "10000000-0000-4000-8000-0000000004ba"
OP_HABIT_CROSS_UPDATE = "10000000-0000-4000-8000-0000000004ca"
OP_HABIT_LEGACY_CONFLICT_CREATE = "10000000-0000-4000-8000-0000000004da"
OP_HABIT_LEGACY_CONFLICT_FIRST = "10000000-0000-4000-8000-0000000004ea"
OP_HABIT_LEGACY_CONFLICT_STALE = "10000000-0000-4000-8000-0000000004fa"
ROW_HABIT_COND = "00000000-0000-4000-8000-000000000419"
ROW_HABIT_CROSS = "00000000-0000-4000-8000-000000000420"
ROW_HABIT_LEGACY_CONFLICT = "00000000-0000-4000-8000-000000000421"
OP_TICK_HABIT_CREATE = "10000000-0000-4000-8000-0000000005a9"
OP_TICK_LEGACY_FIRST = "10000000-0000-4000-8000-0000000005b9"
OP_TICK_LEGACY_UNTICK = "10000000-0000-4000-8000-0000000005c9"
OP_TICK_LEGACY_STALE = "10000000-0000-4000-8000-0000000005d9"
OP_TICK_COND_CREATE = "10000000-0000-4000-8000-0000000005e9"
OP_TICK_COND_RACE_A = "10000000-0000-4000-8000-0000000005f9"
OP_TICK_COND_RACE_B = "10000000-0000-4000-8000-0000000005aa"
OP_TICK_COND_RETICK = "10000000-0000-4000-8000-0000000005ba"
OP_TICK_COND_STALE = "10000000-0000-4000-8000-0000000005ca"
OP_TICK_COND_UNKNOWN = "10000000-0000-4000-8000-0000000005da"
OP_TICK_COND_FINAL = "10000000-0000-4000-8000-0000000005ab"
OP_TICK_LEGACY_UPGRADED = "10000000-0000-4000-8000-0000000005ea"
OP_TICK_NEVER_PRESENT = "10000000-0000-4000-8000-0000000005fa"
ROW_TICK_HABIT = "00000000-0000-4000-8000-000000000422"
OP_CHECKIN_COND_CREATE = "10000000-0000-4000-8000-0000000006a1"
OP_CHECKIN_COND_UPDATE = "10000000-0000-4000-8000-0000000006b1"
OP_CHECKIN_COND_STALE = "10000000-0000-4000-8000-0000000006c1"
OP_CHECKIN_COND_UNKNOWN = "10000000-0000-4000-8000-0000000006d1"
OP_CHECKIN_LEGACY_UPGRADED = "10000000-0000-4000-8000-0000000006e1"
OP_MODE_COND_CREATE = "10000000-0000-4000-8000-0000000006a2"
OP_MODE_COND_UPDATE = "10000000-0000-4000-8000-0000000006b2"
OP_MODE_COND_STALE = "10000000-0000-4000-8000-0000000006c2"
OP_MODE_COND_CLEAR = "10000000-0000-4000-8000-0000000006d2"
OP_MODE_ONLY_CREATE = "10000000-0000-4000-8000-0000000006a3"
OP_MODE_ONLY_CLEAR = "10000000-0000-4000-8000-0000000006b3"
OP_MODE_ONLY_UNKNOWN_RESET = "10000000-0000-4000-8000-0000000006c3"
OP_MODE_LEGACY_UPGRADED = "10000000-0000-4000-8000-0000000006d3"
OP_CHECKIN_LEGACY_CONFLICT_CREATE = "10000000-0000-4000-8000-0000000006a4"
OP_CHECKIN_LEGACY_CONFLICT_FIRST = "10000000-0000-4000-8000-0000000006b4"
OP_CHECKIN_LEGACY_CONFLICT_STALE = "10000000-0000-4000-8000-0000000006c4"
CHECKIN_LEGACY_CONFLICT_DAY = "2026-11-18"
CHECKIN_COND_DAY = "2026-11-11"
CHECKIN_MODE_ONLY_DAY = "2026-11-12"
CHECKIN_UPGRADED_DAY = "2026-11-13"
CHECKIN_DIRECT_DAY = "2026-11-14"
OP_JOURNEY_LEGACY_OPEN = "10000000-0000-4000-8000-0000000007a1"
OP_JOURNEY_LEGACY_CLOSE = "10000000-0000-4000-8000-0000000007b1"
OP_JOURNEY_LEGACY_UPGRADED = "10000000-0000-4000-8000-0000000007c1"
OP_JOURNEY_COND_CLOSE = "10000000-0000-4000-8000-0000000007a2"
OP_JOURNEY_COND_REOPEN = "10000000-0000-4000-8000-0000000007b2"
OP_JOURNEY_COND_STALE = "10000000-0000-4000-8000-0000000007c2"
OP_JOURNEY_COND_UNKNOWN = "10000000-0000-4000-8000-0000000007d2"
OP_JOURNEY_COND_JOURNAL = "10000000-0000-4000-8000-0000000007e2"
OP_CUTOVER_LEGACY_RETRY = "10000000-0000-4000-8000-0000000007f2"
OP_CUTOVER_LEGACY_BLOCKED = "10000000-0000-4000-8000-0000000007a3"
OP_CUTOVER_CONDITIONAL = "10000000-0000-4000-8000-0000000007b3"
TICK_LEGACY_DAY = "2026-01-02"
TICK_COND_DAY = "2026-01-03"
TICK_UPGRADED_DAY = "2026-01-04"
TICK_NEVER_DAY = "2026-01-05"
TICK_DIRECT_DAY = "2026-01-06"
OP_NEW_DELETE = "10000000-0000-4000-8000-0000000003e3"
OP_NEW_CREATE = "10000000-0000-4000-8000-0000000003f3"
ROW_NEW = "00000000-0000-4000-8000-000000000513"
OP_COND_CREATE = "10000000-0000-4000-8000-0000000003a4"
OP_COND_UPDATE = "10000000-0000-4000-8000-0000000003b4"
OP_COND_STALE_UPDATE = "10000000-0000-4000-8000-0000000003c4"
OP_COND_UNKNOWN_BASE = "10000000-0000-4000-8000-0000000003a6"
OP_COND_STALE_DELETE = "10000000-0000-4000-8000-0000000003d4"
OP_COND_DELETE = "10000000-0000-4000-8000-0000000003e4"
ROW_COND = "00000000-0000-4000-8000-000000000314"
OP_CROSS_CREATE = "10000000-0000-4000-8000-0000000003f4"
OP_CROSS_UPDATE = "10000000-0000-4000-8000-0000000003a5"
ROW_CROSS = "00000000-0000-4000-8000-000000000315"
OP_SKEW_CREATE = "10000000-0000-4000-8000-0000000003b6"
OP_SKEW_PAST = "10000000-0000-4000-8000-0000000003c6"
OP_SKEW_FUTURE = "10000000-0000-4000-8000-0000000003d6"
ROW_SKEW = "00000000-0000-4000-8000-000000000316"
ROW_LEGACY = "00000000-0000-4000-8000-000000000613"
CORE_USER_ID = "00000000-0000-4000-8000-0000000000c2"
CORE_EMAIL = "wellness-core-sync@test.dev"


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


def open_row_locker(pg_port: int, table: str, row_id: str):
    env = os.environ.copy()
    env["PGPASSWORD"] = "postgres"
    process = subprocess.Popen(
        [
            "psql", "-h", "127.0.0.1", "-p", str(pg_port),
            "-U", "postgres", "-qX", "-v", "ON_ERROR_STOP=1",
        ],
        stdin=subprocess.PIPE,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        text=True,
        env=env,
    )
    process.stdin.write("begin;\n")
    process.stdin.write(
        f"select id from public.{table} where id = '{row_id}' for update;\n"
    )
    process.stdin.flush()
    return process


def close_row_locker(process):
    try:
        process.stdin.write("commit;\n")
        process.stdin.flush()
        process.stdin.close()
    except (BrokenPipeError, OSError):
        pass
    try:
        process.wait(timeout=5)
    except subprocess.TimeoutExpired:
        process.kill()
        process.wait()


def wait_for_two_blocked_path_writes(pg_port: int) -> bool:
    deadline = time.time() + 10
    while time.time() < deadline:
        if CoreGateway.path_step_write_arrived >= 2:
            waiting = psql_scalar(
                pg_port,
                "select count(*) from pg_stat_activity "
                "where datname = 'postgres' and usename = 'authenticator' "
                "and wait_event_type = 'Lock'",
            )
            if waiting == "2":
                return True
        time.sleep(0.05)
    return False


def local_rewrite(body: str) -> str:
    body = re.sub(
        r"create extension if not exists (vector|pg_cron|pg_net)\s*;",
        r"-- \g<0>",
        body,
        flags=re.IGNORECASE,
    )
    body = re.sub(r"\bvector\s*\(\s*\d+\s*\)", "float8[]", body)
    body = re.sub(r"::\s*vector\b", "::float8[]", body)
    body = re.sub(
        r"using hnsw \((\w+) vector_cosine_ops\)",
        r"using gin (\1)",
        body,
        flags=re.IGNORECASE,
    )
    return re.sub(r"\bvector\b", "float8[]", body)


def jwt(sub: str, expires_at: int, email: str = "sync-race@test.dev") -> str:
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


def rpc(port: int, token: str, function: str, payload: dict):
    body = json.dumps(payload, separators=(",", ":")).encode()
    request = urllib.request.Request(
        f"http://127.0.0.1:{port}/rpc/{function}",
        data=body,
        method="POST",
        headers={
            "content-type": "application/json",
            "authorization": f"Bearer {token}",
        },
    )
    try:
        with urllib.request.urlopen(request, timeout=15) as response:
            return response.status, json.loads(response.read())
    except urllib.error.HTTPError as error:
        raw = error.read()
        try:
            payload = json.loads(raw)
        except json.JSONDecodeError:
            payload = {"raw": raw.decode("utf-8", "replace")}
        return error.code, payload


def rest_write(port: int, token: str, method: str, path: str, payload=None, prefer: str | None = None):
    body = None if payload is None else json.dumps(payload, separators=(",", ":")).encode()
    headers = {
        "content-type": "application/json",
        "authorization": f"Bearer {token}",
    }
    if prefer is not None:
        headers["prefer"] = prefer
    request = urllib.request.Request(
        f"http://127.0.0.1:{port}/{path}",
        data=body,
        method=method,
        headers=headers,
    )
    try:
        with urllib.request.urlopen(request, timeout=15) as response:
            raw = response.read()
            return response.status, json.loads(raw) if raw else None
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


def write_payload(operation: str, row: str, body: str, created: str, local_day: str | None, deleted=False):
    return {
        "p_operation_id": operation,
        "p_entry_id": row,
        "p_body": body,
        "p_shared_at": None,
        "p_created_at": created,
        "p_local_day": local_day,
        "p_deleted": deleted,
    }


def conditional_payload(operation: str, row: str, body: str, base_revision, deleted=False):
    payload = write_payload(
        operation, row, body, "2002-02-02T00:00:00Z", "2002-02-02", deleted
    )
    payload["p_base_revision"] = base_revision
    return payload


def record_payload(operation: str, row: str, title: str, deleted=False):
    return {
        "p_operation_id": operation,
        "p_item_id": row,
        "p_kind": "medication",
        "p_title": title,
        "p_note": None,
        "p_occurred_on": None,
        "p_mira_shared": False,
        "p_created_at": "2026-01-01T00:00:00Z",
        "p_deleted": deleted,
    }


def conditional_record_payload(operation: str, row: str, title: str, base_revision, deleted=False):
    payload = record_payload(operation, row, title, deleted)
    payload["p_base_revision"] = base_revision
    return payload



def guide_line_payload(operation: str, row: str, body: str, archived=False):
    return {
        "p_operation_id": operation,
        "p_line_id": row,
        "p_section": "s1",
        "p_kind": "note",
        "p_body": body,
        "p_mode": None,
        "p_sort_order": 0,
        "p_source": "member",
        "p_affirmed_at": "2026-01-01T00:00:00Z",
        "p_created_at": "2026-01-01T00:00:00Z",
        "p_archived_at": "2026-01-02T00:00:00Z" if archived else None,
        "p_link_type": None,
        "p_link_ref": None,
        "p_pair_id": None,
        "p_provider_include": False,
    }


def conditional_guide_line_payload(operation: str, row: str, body: str, base_revision, archived=False):
    payload = guide_line_payload(operation, row, body, archived)
    payload["p_base_revision"] = base_revision
    return payload


def guide_section_payload(operation: str, shared, section="s1"):
    return {
        "p_operation_id": operation,
        "p_section": section,
        "p_mira_shared_at": "2026-01-01T00:00:00Z" if shared else None,
    }


def conditional_guide_section_payload(operation: str, shared, base_revision):
    payload = guide_section_payload(operation, shared)
    payload["p_base_revision"] = base_revision
    return payload



def habit_payload(operation: str, row: str, name: str, small=None, archived=False):
    return {
        "p_operation_id": operation,
        "p_habit_id": row,
        "p_name": name,
        "p_small_version": small,
        "p_sort_order": 0,
        "p_created_at": "2026-01-01T00:00:00Z",
        "p_archived_at": "2026-01-02T00:00:00Z" if archived else None,
    }


def conditional_habit_payload(operation: str, row: str, name: str, base_revision, small=None, archived=False):
    payload = habit_payload(operation, row, name, small, archived)
    payload["p_base_revision"] = base_revision
    return payload


def habit_tick_payload(operation: str, habit: str, day: str, done: bool):
    return {
        "p_operation_id": operation,
        "p_habit_id": habit,
        "p_day": day,
        "p_done": done,
    }


def conditional_habit_tick_payload(operation: str, habit: str, day: str, done: bool, base_revision):
    payload = habit_tick_payload(operation, habit, day, done)
    payload["p_base_revision"] = base_revision
    return payload


def checkin_payload(operation: str, day: str, mood: int, note: str):
    return {
        "p_operation_id": operation,
        "p_day": day,
        "p_mood": mood,
        "p_energy": 3,
        "p_sensory_load": 4,
        "p_mira_reads": True,
        "p_note": note,
    }


def conditional_checkin_payload(operation: str, day: str, mood: int, note: str, base_revision):
    payload = checkin_payload(operation, day, mood, note)
    payload["p_base_revision"] = base_revision
    return payload


def day_mode_payload(operation: str, day: str, mode):
    return {
        "p_operation_id": operation,
        "p_day": day,
        "p_mode": mode,
    }


def conditional_day_mode_payload(operation: str, day: str, mode, base_revision):
    payload = day_mode_payload(operation, day, mode)
    payload["p_base_revision"] = base_revision
    return payload



def journey_payload(operation_id: str, part: str, allowed: bool):
    return {
        "p_operation_id": operation_id,
        "p_part": part,
        "p_allowed": allowed,
    }


def conditional_journey_payload(operation_id: str, part: str, allowed: bool, base_revision):
    payload = journey_payload(operation_id, part, allowed)
    payload["p_base_revision"] = base_revision
    return payload


def tick_receipt_count_sql(user: str, habit: str, day: str):
    return (
        "select count(*) from public.portal_member_sync_operations "
        f"where user_id = '{user}' and coll = 'portal_habit_logs' "
        f"and row_id = '{habit}:{day}'"
    )


def habit_receipt_count_sql(user: str, habit: str):
    return (
        "select count(*) from public.portal_member_sync_operations "
        f"where user_id = '{user}' and coll = 'portal_habits' "
        f"and row_id = '{habit}'"
    )


def deleted_refusal(result, expected: str) -> bool:
    return result[0] == 400 and isinstance(result[1], dict) and result[1].get("message") == expected


def race_two(port: int, token: str, function: str, first: dict, second: dict):
    barrier = threading.Barrier(3)

    def one(payload):
        barrier.wait()
        return rpc(port, token, function, payload)

    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        a = pool.submit(one, first)
        b = pool.submit(one, second)
        barrier.wait()
        return a.result(), b.result()


def race_actions(first, second):
    barrier = threading.Barrier(3)

    def one(action):
        barrier.wait()
        return action()

    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        a = pool.submit(one, first)
        b = pool.submit(one, second)
        barrier.wait()
        return a.result(), b.result()


class CoreGateway(http.server.BaseHTTPRequestHandler):
    """Supabase-shaped loopback gateway in front of bare PostgREST.

    The public Wellness core correctly speaks Supabase's `/rest/v1` and
    `/auth/v1` shapes. The disposable fixture exposes bare PostgREST, so this
    adapter strips the REST prefix and answers only the synthetic sign-in and
    renewal calls needed by the probe. Bearer-token authorization itself is
    still enforced by PostgREST's real JWT verification.
    """

    postgrest_port = 0
    drop_first_journal_sync = True
    dropped_journal_sync = 0
    path_step_write_barrier = False
    path_step_write_arrived = 0
    path_step_write_condition = threading.Condition()
    user_id = CORE_USER_ID
    email = CORE_EMAIL
    protocol_version = "HTTP/1.1"

    def log_message(self, _format, *args):
        return

    def do_GET(self):
        self.handle_any()

    def do_POST(self):
        self.handle_any()

    def do_PATCH(self):
        self.handle_any()

    def do_DELETE(self):
        self.handle_any()

    def answer_json(self, status: int, value):
        raw = json.dumps(value, separators=(",", ":")).encode()
        self.send_response(status)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def session_payload(self):
        now = int(time.time())
        return {
            "access_token": jwt(self.user_id, now + 3600, self.email),
            "refresh_token": "fixture-refresh",
            "token_type": "bearer",
            "expires_in": 3600,
            "user": {"id": self.user_id, "email": self.email},
        }

    def handle_auth(self) -> bool:
        def request_body() -> bytes:
            length = int(self.headers.get("content-length") or 0)
            return self.rfile.read(length) if length else b"{}"

        if self.path.startswith("/auth/v1/verify") and self.command == "POST":
            try:
                payload = json.loads(request_body())
            except json.JSONDecodeError:
                payload = {}
            if payload.get("email") != self.email or payload.get("token") != "123456":
                self.answer_json(400, {"code": "otp_invalid", "message": "invalid code"})
            else:
                self.answer_json(200, self.session_payload())
            return True
        if self.path.startswith("/auth/v1/token") and self.command == "POST":
            try:
                payload = json.loads(request_body())
            except json.JSONDecodeError:
                payload = {}
            if payload.get("refresh_token") != "fixture-refresh":
                self.answer_json(400, {"code": "refresh_token_not_found", "message": "missing refresh token"})
            else:
                self.answer_json(200, self.session_payload())
            return True
        if self.path.startswith("/auth/v1/user") and self.command == "GET":
            if not self.headers.get("authorization", "").startswith("Bearer "):
                self.answer_json(401, {"code": "no_authorization", "message": "missing bearer token"})
            else:
                self.answer_json(200, {"id": self.user_id, "email": self.email})
            return True
        if self.path.startswith("/auth/v1/otp") and self.command == "POST":
            self.answer_json(200, {})
            return True
        return False

    def hold_for_path_step_write_race(self, target_path: str) -> bool:
        if not CoreGateway.path_step_write_barrier:
            return False
        is_write = (
            self.command == "PATCH"
            and target_path.startswith("/portal_path_enrollments?")
        ) or (
            self.command == "POST"
            and target_path.startswith("/rpc/portal_path_step_write")
        )
        if not is_write:
            return False
        condition = CoreGateway.path_step_write_condition
        with condition:
            CoreGateway.path_step_write_arrived += 1
            if CoreGateway.path_step_write_arrived >= 2:
                condition.notify_all()
                return False
            if not condition.wait_for(lambda: CoreGateway.path_step_write_arrived >= 2, timeout=10):
                self.answer_json(500, {"message": "path-step write race counterpart missing"})
                return True
        return False

    def handle_any(self):
        if self.handle_auth():
            return
        if self.path.startswith("/functions/v1/portal-embed") and self.command == "POST":
            length = int(self.headers.get("content-length") or 0)
            if length:
                self.rfile.read(length)
            self.answer_json(200, {})
            return
        prefix = "/rest/v1"
        if not self.path.startswith(prefix + "/"):
            self.answer_json(404, {"message": "not found"})
            return
        length = int(self.headers.get("content-length") or 0)
        body = self.rfile.read(length) if length else None
        target_path = self.path[len(prefix):]
        headers = {}
        for name in ("authorization", "content-type", "accept", "prefer"):
            value = self.headers.get(name)
            if value:
                headers[name] = value
        if self.hold_for_path_step_write_race(target_path):
            return
        upstream = urllib.request.Request(
            f"http://127.0.0.1:{self.postgrest_port}{target_path}",
            data=body,
            method=self.command,
            headers=headers,
        )
        try:
            with urllib.request.urlopen(upstream, timeout=20) as response:
                raw = response.read()
                status = response.status
        except urllib.error.HTTPError as error:
            raw = error.read()
            status = error.code
        except OSError as error:
            self.answer_json(502, {"message": f"fixture upstream failure: {error}"})
            return
        if (
            self.command == "POST"
            and target_path.startswith("/rpc/portal_journal_sync_write")
            and status == 200
            and CoreGateway.drop_first_journal_sync
        ):
            # The server committed the write, but the caller never receives
            # the response: the uncertainty a durable operation id exists for.
            CoreGateway.drop_first_journal_sync = False
            CoreGateway.dropped_journal_sync += 1
            self.close_connection = True
            return
        self.send_response(status)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(raw)))
        self.end_headers()
        try:
            if raw:
                self.wfile.write(raw)
        except BrokenPipeError:
            pass


def core_gateway(postgrest_port: int):
    CoreGateway.postgrest_port = postgrest_port
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), CoreGateway)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    return server


def run_core_example(db_path: Path, mode: str, gateway_port: int, *arguments: str):
    args = [
        "cargo", "run", "-q", "--manifest-path", ROOT / "Cargo.toml",
        "-p", "dutiva-core", "--example", "wellness-row-sync-probe",
        "--features", "wellness", "--",
        db_path, f"http://127.0.0.1:{gateway_port}", CORE_EMAIL, mode,
    ]
    args.extend(arguments)
    probe = run(args)
    lines = [line for line in probe.stdout.splitlines() if line.strip()]
    try:
        return json.loads(lines[-1])
    except (IndexError, json.JSONDecodeError) as error:
        raise RuntimeError(f"Wellness core probe gave no result object\n{probe.stdout}") from error


def pull_core_result(db_path: Path, gateway_port: int):
    result = run_core_example(db_path, "pull", gateway_port)
    rows = result.get("entries")
    records = result.get("record_items")
    habits = result.get("habits")
    guide_lines = result.get("guide_lines")
    guide_shared = result.get("guide_shared")
    checkins = result.get("checkins")
    journey = result.get("journey")
    if (
        not isinstance(rows, list)
        or not isinstance(records, list)
        or not isinstance(habits, list)
        or not isinstance(guide_lines, list)
        or not isinstance(guide_shared, list)
        or not isinstance(checkins, list)
        or not isinstance(journey, dict)
    ):
        raise RuntimeError(f"Wellness core pull probe result failed: {result!r}")
    try:
        return (
            {row["id"]: row for row in rows},
            {row["id"]: row for row in records},
            {row["id"]: row for row in habits},
            {row["id"]: row for row in guide_lines},
            set(guide_shared),
            {row["day"]: row for row in checkins},
            journey,
        )
    except (TypeError, KeyError) as error:
        raise RuntimeError(
            "Wellness core pull rows were malformed: "
            f"{rows!r} {records!r} {habits!r} {guide_lines!r} {guide_shared!r} {checkins!r} {journey!r}"
        ) from error


def pull_core_entries(db_path: Path, gateway_port: int):
    return pull_core_result(db_path, gateway_port)[0]


def pull_core_records(db_path: Path, gateway_port: int):
    return pull_core_result(db_path, gateway_port)[1]



def pull_core_habits(db_path: Path, gateway_port: int):
    return pull_core_result(db_path, gateway_port)[2]


def pull_core_guide(db_path: Path, gateway_port: int):
    result = pull_core_result(db_path, gateway_port)
    return result[3], result[4]


def pull_core_checkins(db_path: Path, gateway_port: int):
    return pull_core_result(db_path, gateway_port)[5]



def pull_core_journey(db_path: Path, gateway_port: int):
    return pull_core_result(db_path, gateway_port)[6]


def require_exact_core_entries(rows, expected_ids: set[str], context: str):
    if set(rows) != expected_ids:
        raise RuntimeError(
            f"{context} rows diverged: got {sorted(rows)} expected {sorted(expected_ids)}"
        )
    pending = sorted(row_id for row_id, row in rows.items() if row.get("pending_sync"))
    if pending:
        raise RuntimeError(f"{context} rows still pending after sync: {pending}")


def page_filler_uuid(prefix: str, index: int) -> str:
    return f"{prefix}-0000-4000-8000-{index:012x}"


def require_core_row(rows, row_id: str, body: str, context: str):
    row = rows.get(row_id)
    if row is None:
        raise RuntimeError(f"{context} row {row_id} missing: {sorted(rows)}")
    if row.get("body") != body or row.get("pending_sync"):
        raise RuntimeError(f"{context} row state diverged: {row!r}")


def main():
    if not shutil.which("docker"):
        raise RuntimeError("docker is required for the disposable PostgreSQL/PostgREST containers")
    if not shutil.which("psql"):
        raise RuntimeError("psql is required for the disposable PostgreSQL fixture")

    suffix = f"{os.getpid()}-{int(time.time())}"
    pg_name = f"wellness-sync-pg-{suffix}"
    rest_name = f"wellness-sync-rest-{suffix}"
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
        with tempfile.TemporaryDirectory(prefix="wellness-postgrest-sql-") as rewritten:
            rewrite_dir = Path(rewritten)
            for migration in sorted(MIGRATIONS.glob("*.sql")):
                target = rewrite_dir / migration.name
                target.write_text(local_rewrite(migration.read_text()), encoding="utf-8")
                psql(pg_port, "-f", target)

        psql(pg_port, "-f", TESTS / "journal_sync_race_setup.sql")
        psql(pg_port, "-c", f"""
insert into auth.users (id, email, email_confirmed_at, raw_user_meta_data) values
  ('{CORE_USER_ID}', '{CORE_EMAIL}', now(),
   '{{"adult_declared":true,"adult_declaration_version":"2026-12-10"}}'::jsonb);
""")
        rest_password = secrets.token_urlsafe(18)
        psql(pg_port, "-c", "\n".join([
            f"create role authenticator login password '{rest_password}' noinherit;",
            "grant anon, authenticated to authenticator;",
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
            # Match Supabase/PostgREST's bounded collection page explicitly so
            # conflict evidence can never depend on an unpaginated answer.
            "-e", "PGRST_DB_MAX_ROWS=1000",
            POSTGREST_IMAGE,
        )
        try:
            wait_for_postgrest(rest_port)
            token = jwt(USER_ID, int(time.time()) + 3600)

            same = write_payload(
                OP_SAME, ROW_SAME, "race-same-operation",
                "2001-01-01T00:00:00Z", "2000-12-31",
            )
            same_a, same_b = race_two(rest_port, token, "portal_journal_sync_write", same, dict(same))
            if same_a[0] != 200 or same_b[0] != 200 or same_a[1] != same_b[1]:
                raise RuntimeError(f"same-operation PostgREST race failed: {same_a!r} / {same_b!r}")
            same_state = psql_scalar(
                pg_port,
                "select (select count(*) from public.portal_journal_entries "
                f"where id = '{ROW_SAME}' and body = 'race-same-operation') || '|' || "
                "(select count(*) from public.portal_member_sync_operations "
                f"where user_id = '{USER_ID}' and operation_id = '{OP_SAME}')",
            )
            if same_state != "1|1":
                raise RuntimeError(f"same-operation PostgREST state failed: {same_state}")

            altered_same = write_payload(
                OP_SAME, ROW_SAME, "altered-facts-under-same-operation",
                "2001-01-01T00:00:00Z", "2000-12-31",
            )
            altered_result = rpc(rest_port, token, "portal_journal_sync_write", altered_same)
            if not deleted_refusal(altered_result, "key_conflict"):
                raise RuntimeError(f"altered-operation PostgREST refusal failed: {altered_result!r}")
            exact_after_conflict = rpc(rest_port, token, "portal_journal_sync_write", same)
            if exact_after_conflict[0] != 200 or exact_after_conflict[1] != same_a[1]:
                raise RuntimeError(
                    "exact replay after altered-operation conflict failed: "
                    f"{exact_after_conflict!r} / {same_a[1]!r}"
                )

            conditional_create = conditional_payload(
                OP_COND_CREATE, ROW_COND, "conditional-create", None
            )
            create_result = rpc(rest_port, token, "portal_journal_sync_write", conditional_create)
            if create_result[0] != 200:
                raise RuntimeError(f"conditional create failed: {create_result!r}")
            create_revision = int(create_result[1]["revision"])
            altered_conditional = conditional_payload(
                OP_COND_CREATE, ROW_COND, "altered-conditional-create", None
            )
            altered_conditional_result = rpc(
                rest_port, token, "portal_journal_sync_write", altered_conditional
            )
            if not deleted_refusal(altered_conditional_result, "key_conflict"):
                raise RuntimeError(
                    f"altered conditional operation was not refused: {altered_conditional_result!r}"
                )
            exact_conditional = rpc(rest_port, token, "portal_journal_sync_write", conditional_create)
            if exact_conditional[0] != 200 or exact_conditional[1] != create_result[1]:
                raise RuntimeError(
                    f"exact conditional replay failed: {exact_conditional!r} / {create_result!r}"
                )

            correct_update = conditional_payload(
                OP_COND_UPDATE, ROW_COND, "conditional-update", create_revision
            )
            update_result = rpc(rest_port, token, "portal_journal_sync_write", correct_update)
            if update_result[0] != 200:
                raise RuntimeError(f"conditional correct-base update failed: {update_result!r}")
            update_revision = int(update_result[1]["revision"])
            if update_revision <= create_revision:
                raise RuntimeError(
                    f"conditional update did not advance the server revision: {update_result!r}"
                )
            stale_update = conditional_payload(
                OP_COND_STALE_UPDATE, ROW_COND, "stale-update", create_revision
            )
            stale_update_result = rpc(rest_port, token, "portal_journal_sync_write", stale_update)
            if not deleted_refusal(stale_update_result, "sync_conflict"):
                raise RuntimeError(f"stale update was not refused: {stale_update_result!r}")
            unknown_base = conditional_payload(
                OP_COND_UNKNOWN_BASE, ROW_COND, "unknown-base-update", None
            )
            unknown_base_result = rpc(rest_port, token, "portal_journal_sync_write", unknown_base)
            if not deleted_refusal(unknown_base_result, "sync_conflict"):
                raise RuntimeError(f"unknown-base update was not refused: {unknown_base_result!r}")
            stale_delete = conditional_payload(
                OP_COND_STALE_DELETE, ROW_COND, "stale-delete", create_revision, deleted=True
            )
            stale_delete_result = rpc(rest_port, token, "portal_journal_sync_write", stale_delete)
            if not deleted_refusal(stale_delete_result, "sync_conflict"):
                raise RuntimeError(f"stale delete was not refused: {stale_delete_result!r}")
            correct_delete = conditional_payload(
                OP_COND_DELETE, ROW_COND, "conditional-delete", update_revision, deleted=True
            )
            delete_result = rpc(rest_port, token, "portal_journal_sync_write", correct_delete)
            if delete_result[0] != 200:
                raise RuntimeError(f"conditional correct-base delete failed: {delete_result!r}")
            conditional_state = psql_scalar(
                pg_port,
                "select (select count(*) from public.portal_journal_entries "
                f"where id = '{ROW_COND}') || '|' || "
                "(select count(*) from public.portal_sync_tombstones "
                f"where user_id = '{USER_ID}' and row_id = '{ROW_COND}') || '|' || "
                "(select count(*) from public.portal_member_sync_operations "
                f"where user_id = '{USER_ID}' and row_id = '{ROW_COND}') || '|' || "
                f"(select coalesce((select body from public.portal_journal_entries where id = '{ROW_COND}'), ''))",
            )
            if conditional_state != "0|1|3|":
                raise RuntimeError(f"conditional write exact state failed: {conditional_state}")

            altered_base_only = dict(correct_update)
            altered_base_only["p_base_revision"] = update_revision + 999
            altered_base_result = rpc(
                rest_port, token, "portal_journal_sync_write", altered_base_only
            )
            if not deleted_refusal(altered_base_result, "key_conflict"):
                raise RuntimeError(
                    f"altered conditional base was not refused: {altered_base_result!r}"
                )

            cross_upgrade_create = write_payload(
                OP_CROSS_CREATE, ROW_CROSS, "legacy-write-upgraded-retry",
                "2003-03-03T00:00:00Z", "2003-03-03",
            )
            legacy_cross_result = rpc(
                rest_port, token, "portal_journal_sync_write", cross_upgrade_create
            )
            if legacy_cross_result[0] != 200:
                raise RuntimeError(f"legacy compatibility create failed: {legacy_cross_result!r}")
            upgraded_cross_retry = dict(cross_upgrade_create)
            upgraded_cross_retry["p_base_revision"] = None
            upgraded_cross_result = rpc(
                rest_port, token, "portal_journal_sync_write", upgraded_cross_retry
            )
            if upgraded_cross_result[0] != 200 or upgraded_cross_result[1] != legacy_cross_result[1]:
                raise RuntimeError(
                    "upgraded retry did not replay the legacy receipt: "
                    f"{upgraded_cross_result!r} / {legacy_cross_result!r}"
                )
            cross_update = write_payload(
                OP_CROSS_UPDATE, ROW_CROSS, "legacy-update-upgraded-retry",
                "2003-03-03T00:00:00Z", "2003-03-03",
            )
            legacy_update_result = rpc(
                rest_port, token, "portal_journal_sync_write", cross_update
            )
            if legacy_update_result[0] != 200:
                raise RuntimeError(f"legacy compatibility update failed: {legacy_update_result!r}")
            upgraded_update_retry = dict(cross_update)
            upgraded_update_retry["p_base_revision"] = int(legacy_cross_result[1]["revision"])
            upgraded_update_result = rpc(
                rest_port, token, "portal_journal_sync_write", upgraded_update_retry
            )
            if upgraded_update_result[0] != 200 or upgraded_update_result[1] != legacy_update_result[1]:
                raise RuntimeError(
                    "upgraded retry did not replay the legacy update receipt: "
                    f"{upgraded_update_result!r} / {legacy_update_result!r}"
                )

            skew_create = conditional_payload(
                OP_SKEW_CREATE, ROW_SKEW, "clock-skew-base", None
            )
            skew_create_result = rpc(rest_port, token, "portal_journal_sync_write", skew_create)
            if skew_create_result[0] != 200:
                raise RuntimeError(f"clock-skew create failed: {skew_create_result!r}")
            skew_revision = int(skew_create_result[1]["revision"])
            past_clock = conditional_payload(
                OP_SKEW_PAST, ROW_SKEW, "past clock admitted first", skew_revision
            )
            past_clock["p_created_at"] = "1970-01-01T00:00:00Z"
            past_clock["p_local_day"] = "1970-01-01"
            past_clock_result = rpc(rest_port, token, "portal_journal_sync_write", past_clock)
            if past_clock_result[0] != 200:
                raise RuntimeError(f"past-clock conditional write failed: {past_clock_result!r}")
            future_clock = conditional_payload(
                OP_SKEW_FUTURE, ROW_SKEW, "future clock stale write", skew_revision
            )
            future_clock["p_created_at"] = "2999-01-01T00:00:00Z"
            future_clock["p_local_day"] = "2999-01-01"
            future_clock_result = rpc(rest_port, token, "portal_journal_sync_write", future_clock)
            if not deleted_refusal(future_clock_result, "sync_conflict"):
                raise RuntimeError(
                    f"future-clock stale write was not refused: {future_clock_result!r}"
                )
            skew_state = psql_scalar(
                pg_port,
                "select (select count(*) from public.portal_journal_entries "
                f"where user_id = '{USER_ID}' and id = '{ROW_SKEW}' "
                "and body = 'past clock admitted first') || '|' || "
                "(select count(*) from public.portal_member_sync_operations "
                f"where user_id = '{USER_ID}' and row_id = '{ROW_SKEW}') || '|' || "
                "(select count(*) from public.portal_sync_tombstones "
                f"where user_id = '{USER_ID}' and row_id = '{ROW_SKEW}')",
            )
            if skew_state != "1|2|0":
                raise RuntimeError(f"clock-skew admission state failed: {skew_state}")
            print(f"wellness conditional clock-skew probe: state={skew_state}")

            edit_a = write_payload(
                OP_A, ROW_DISTINCT, "race-device-a",
                "2999-01-01T00:00:00Z", "2998-12-31",
            )
            edit_b = write_payload(
                OP_B, ROW_DISTINCT, "race-device-b",
                "2001-01-01T00:00:00Z", "2000-12-31",
            )
            edit_a_result, edit_b_result = race_two(rest_port, token, "portal_journal_sync_write", edit_a, edit_b)
            if edit_a_result[0] != 200 or edit_b_result[0] != 200:
                raise RuntimeError(
                    "concurrent-device PostgREST writes failed: "
                    f"{edit_a_result!r} / {edit_b_result!r}"
                )
            distinct_state = psql_scalar(
                pg_port,
                "select (select body || '|' || sync_revision from public.portal_journal_entries "
                f"where id = '{ROW_DISTINCT}') || '|' || "
                "(select count(*) from public.portal_member_sync_operations "
                f"where user_id = '{USER_ID}' and row_id = '{ROW_DISTINCT}') || '|' || "
                "(select max((result->>'revision')::bigint) from public.portal_member_sync_operations "
                f"where user_id = '{USER_ID}' and row_id = '{ROW_DISTINCT}')",
            )
            match = re.fullmatch(r"(race-device-[ab])\|(\d+)\|2\|(\d+)", distinct_state)
            if not match or match.group(2) != match.group(3):
                raise RuntimeError(f"concurrent-device PostgREST ordering failed: {distinct_state}")

            delete = write_payload(
                OP_DELETE, ROW_DELETE, "race-initial",
                "2026-01-01T00:00:00Z", None, deleted=True,
            )
            update = write_payload(
                OP_UPDATE, ROW_DELETE, "race-update-during-delete",
                "2026-01-01T00:00:00Z", None,
            )
            delete_result, update_result = race_two(rest_port, token, "portal_journal_sync_write", delete, update)
            if delete_result[0] != 200 or not (update_result[0] == 200 or deleted_refusal(update_result, "journal_entry_deleted")):
                raise RuntimeError(
                    "delete/update PostgREST race returned an invalid outcome: "
                    f"{delete_result!r} / {update_result!r}"
                )
            delete_state = psql_scalar(
                pg_port,
                "select (select count(*) from public.portal_journal_entries "
                f"where id = '{ROW_DELETE}') || '|' || "
                "(select count(*) from public.portal_sync_tombstones "
                f"where user_id = '{USER_ID}' and row_id = '{ROW_DELETE}') || '|' || "
                "(select count(*) from public.portal_member_sync_operations "
                f"where user_id = '{USER_ID}' and operation_id = '{OP_DELETE}') || '|' || "
                "(select coalesce(max((result->>'revision')::bigint), 0) from public.portal_member_sync_operations "
                f"where user_id = '{USER_ID}' and operation_id = '{OP_DELETE}') || '|' || "
                "(select coalesce(max((result->>'revision')::bigint), 0) from public.portal_member_sync_operations "
                f"where user_id = '{USER_ID}' and operation_id = '{OP_UPDATE}')",
            )
            parts = delete_state.split("|")
            if (
                len(parts) != 5
                or parts[0] != "0"
                or parts[1] != "1"
                or parts[2] != "1"
                or int(parts[3]) <= int(parts[4])
            ):
                raise RuntimeError(f"delete/update PostgREST atomicity failed: {delete_state}")

            # The health-record writer uses the same tombstone machinery but
            # its own RPC and error surface. Race its delete/update boundary
            # through PostgREST too, so the shared AFTER-write barrier is not
            # inferred only from the journal proof.
            psql(pg_port, "-c", """
insert into public.portal_health_items
  (id, user_id, kind, title, detail, created_at)
values ('00000000-0000-4000-8000-000000000413',
        '00000000-0000-4000-8000-0000000000c1',
        'medication', 'race-record-initial', null, '2026-01-01T00:00:00Z');
create or replace function public.test_health_sync_pause()
returns trigger
language plpgsql
as $test$
begin
  if (tg_op in ('INSERT', 'UPDATE') and new.title like 'race-record-%')
    or (tg_op = 'DELETE' and old.title like 'race-record-%') then
    perform pg_sleep(0.2);
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$test$;
drop trigger if exists test_health_sync_pause on public.portal_health_items;
create trigger test_health_sync_pause
  before insert or update or delete on public.portal_health_items
  for each row execute function public.test_health_sync_pause();
""")
            record_delete = record_payload(OP_RECORD_DELETE, ROW_RECORD, "race-record-initial", deleted=True)
            record_update = record_payload(OP_RECORD_UPDATE, ROW_RECORD, "race-record-update")
            record_delete_result, record_update_result = race_two(
                rest_port, token, "portal_record_sync_write", record_delete, record_update,
            )
            if record_delete_result[0] != 200 or not (record_update_result[0] == 200 or deleted_refusal(record_update_result, "member_row_deleted")):
                raise RuntimeError(
                    "record delete/update PostgREST race returned an invalid outcome: "
                    f"{record_delete_result!r} / {record_update_result!r}"
                )
            record_state = psql_scalar(
                pg_port,
                "select (select count(*) from public.portal_health_items "
                f"where id = '{ROW_RECORD}') || '|' || "
                "(select count(*) from public.portal_sync_tombstones "
                f"where user_id = '{USER_ID}' and coll = 'portal_health_items' and row_id = '{ROW_RECORD}') || '|' || "
                "(select count(*) from public.portal_member_sync_operations "
                f"where user_id = '{USER_ID}' and operation_id = '{OP_RECORD_DELETE}') || '|' || "
                "(select coalesce(max((result->>'revision')::bigint), 0) from public.portal_member_sync_operations "
                f"where user_id = '{USER_ID}' and operation_id = '{OP_RECORD_DELETE}') || '|' || "
                "(select coalesce(max((result->>'revision')::bigint), 0) from public.portal_member_sync_operations "
                f"where user_id = '{USER_ID}' and operation_id = '{OP_RECORD_UPDATE}')",
            )
            parts = record_state.split("|")
            if (
                len(parts) != 5
                or parts[0] != "0"
                or parts[1] != "1"
                or parts[2] != "1"
                or int(parts[3]) <= int(parts[4])
            ):
                raise RuntimeError(f"record delete/update PostgREST atomicity failed: {record_state}")

            record_cond_create = conditional_record_payload(
                OP_RECORD_COND_CREATE, ROW_RECORD_COND, "conditional-record", None
            )
            record_create_result = rpc(
                rest_port, token, "portal_record_sync_write", record_cond_create
            )
            if record_create_result[0] != 200:
                raise RuntimeError(f"conditional record create failed: {record_create_result!r}")
            record_create_revision = int(record_create_result[1]["revision"])
            altered_record_conditional = conditional_record_payload(
                OP_RECORD_COND_CREATE, ROW_RECORD_COND, "altered-conditional-record", None
            )
            altered_record_result = rpc(
                rest_port, token, "portal_record_sync_write", altered_record_conditional
            )
            if not deleted_refusal(altered_record_result, "key_conflict"):
                raise RuntimeError(
                    "altered conditional record operation was not refused: "
                    f"{altered_record_result!r}"
                )
            exact_record_conditional = rpc(
                rest_port, token, "portal_record_sync_write", record_cond_create
            )
            if (
                exact_record_conditional[0] != 200
                or exact_record_conditional[1] != record_create_result[1]
            ):
                raise RuntimeError(
                    "exact conditional record replay failed: "
                    f"{exact_record_conditional!r} / {record_create_result!r}"
                )

            record_correct_update = conditional_record_payload(
                OP_RECORD_COND_UPDATE,
                ROW_RECORD_COND,
                "conditional-record-update",
                record_create_revision,
            )
            record_correct_update["p_mira_shared"] = True
            record_update_result = rpc(
                rest_port, token, "portal_record_sync_write", record_correct_update
            )
            if record_update_result[0] != 200:
                raise RuntimeError(
                    f"conditional correct-base record update failed: {record_update_result!r}"
                )
            record_update_revision = int(record_update_result[1]["revision"])
            if record_update_revision <= record_create_revision:
                raise RuntimeError(
                    "conditional record update did not advance the server revision: "
                    f"{record_update_result!r}"
                )
            record_stale_update = conditional_record_payload(
                OP_RECORD_COND_STALE_UPDATE,
                ROW_RECORD_COND,
                "stale-record-update",
                record_create_revision,
            )
            record_stale_update_result = rpc(
                rest_port, token, "portal_record_sync_write", record_stale_update
            )
            if not deleted_refusal(record_stale_update_result, "sync_conflict"):
                raise RuntimeError(
                    f"stale record update was not refused: {record_stale_update_result!r}"
                )
            record_unknown_base = conditional_record_payload(
                OP_RECORD_COND_UNKNOWN_BASE,
                ROW_RECORD_COND,
                "unknown-base-record-update",
                record_update_revision + 100,
            )
            record_unknown_base_result = rpc(
                rest_port, token, "portal_record_sync_write", record_unknown_base
            )
            if not deleted_refusal(record_unknown_base_result, "sync_conflict"):
                raise RuntimeError(
                    "unknown-base record update was not refused: "
                    f"{record_unknown_base_result!r}"
                )
            record_stale_delete = conditional_record_payload(
                OP_RECORD_COND_STALE_DELETE,
                ROW_RECORD_COND,
                "conditional-record-update",
                record_create_revision,
                deleted=True,
            )
            record_stale_delete_result = rpc(
                rest_port, token, "portal_record_sync_write", record_stale_delete
            )
            if not deleted_refusal(record_stale_delete_result, "sync_conflict"):
                raise RuntimeError(
                    f"stale record delete was not refused: {record_stale_delete_result!r}"
                )
            record_altered_base_only = dict(record_correct_update)
            record_altered_base_only["p_base_revision"] = record_update_revision
            record_altered_base_result = rpc(
                rest_port, token, "portal_record_sync_write", record_altered_base_only
            )
            if not deleted_refusal(record_altered_base_result, "key_conflict"):
                raise RuntimeError(
                    "base-only altered record operation reuse was not refused: "
                    f"{record_altered_base_result!r}"
                )
            record_correct_delete = conditional_record_payload(
                OP_RECORD_COND_DELETE,
                ROW_RECORD_COND,
                "conditional-record-update",
                record_update_revision,
                deleted=True,
            )
            record_delete_result = rpc(
                rest_port, token, "portal_record_sync_write", record_correct_delete
            )
            if record_delete_result[0] != 200:
                raise RuntimeError(
                    f"conditional correct-base record delete failed: {record_delete_result!r}"
                )
            record_conditional_state = psql_scalar(
                pg_port,
                "select (select count(*) from public.portal_health_items "
                f"where user_id = '{USER_ID}' and id = '{ROW_RECORD_COND}') || '|' || "
                "(select count(*) from public.portal_sync_tombstones "
                f"where user_id = '{USER_ID}' and coll = 'portal_health_items' "
                f"and row_id = '{ROW_RECORD_COND}') || '|' || "
                "(select count(*) from public.portal_member_sync_operations "
                f"where user_id = '{USER_ID}' and coll = 'portal_health_items' "
                f"and row_id = '{ROW_RECORD_COND}')",
            )
            if record_conditional_state != "0|1|3":
                raise RuntimeError(
                    "conditional record row/tombstone/receipt state failed: "
                    f"{record_conditional_state}"
                )

            record_cross_create = record_payload(
                OP_RECORD_CROSS_CREATE, ROW_RECORD_CROSS, "legacy-record-create"
            )
            record_cross_create_result = rpc(
                rest_port, token, "portal_record_sync_write", record_cross_create
            )
            if record_cross_create_result[0] != 200:
                raise RuntimeError(f"legacy record create failed: {record_cross_create_result!r}")
            upgraded_record_create_retry = dict(record_cross_create)
            upgraded_record_create_retry["p_base_revision"] = None
            upgraded_record_create_result = rpc(
                rest_port, token, "portal_record_sync_write", upgraded_record_create_retry
            )
            if (
                upgraded_record_create_result[0] != 200
                or upgraded_record_create_result[1] != record_cross_create_result[1]
            ):
                raise RuntimeError(
                    "upgraded exact retry did not replay the legacy record create receipt: "
                    f"{upgraded_record_create_result!r} / {record_cross_create_result!r}"
                )
            record_cross_update = record_payload(
                OP_RECORD_CROSS_UPDATE, ROW_RECORD_CROSS, "legacy-record-update"
            )
            record_cross_update_result = rpc(
                rest_port, token, "portal_record_sync_write", record_cross_update
            )
            if record_cross_update_result[0] != 200:
                raise RuntimeError(f"legacy record update failed: {record_cross_update_result!r}")
            upgraded_record_update_retry = dict(record_cross_update)
            upgraded_record_update_retry["p_base_revision"] = int(
                record_cross_create_result[1]["revision"]
            )
            upgraded_record_update_result = rpc(
                rest_port, token, "portal_record_sync_write", upgraded_record_update_retry
            )
            if (
                upgraded_record_update_result[0] != 200
                or upgraded_record_update_result[1] != record_cross_update_result[1]
            ):
                raise RuntimeError(
                    "upgraded exact retry did not replay the legacy record update receipt: "
                    f"{upgraded_record_update_result!r} / {record_cross_update_result!r}"
                )
            print(
                f"wellness conditional record write/delete evidence: state={record_conditional_state}"
            )

            legacy_conflict_create = guide_line_payload(
                OP_GUIDE_LEGACY_CONFLICT_CREATE,
                ROW_GUIDE_LEGACY_CONFLICT,
                "legacy base guide line",
            )
            legacy_conflict_create_result = rpc(
                rest_port, token, "portal_guide_line_write", legacy_conflict_create
            )
            if legacy_conflict_create_result[0] != 200:
                raise RuntimeError(
                    "legacy guide conflict fixture create failed: "
                    f"{legacy_conflict_create_result!r}"
                )
            legacy_conflict_first = guide_line_payload(
                OP_GUIDE_LEGACY_CONFLICT_FIRST,
                ROW_GUIDE_LEGACY_CONFLICT,
                "first admitted legacy edit",
            )
            legacy_conflict_first_result = rpc(
                rest_port, token, "portal_guide_line_write", legacy_conflict_first
            )
            legacy_conflict_stale = guide_line_payload(
                OP_GUIDE_LEGACY_CONFLICT_STALE,
                ROW_GUIDE_LEGACY_CONFLICT,
                "stale legacy overwrite",
            )
            legacy_conflict_stale_result = rpc(
                rest_port, token, "portal_guide_line_write", legacy_conflict_stale
            )
            if (
                legacy_conflict_first_result[0] != 200
                or legacy_conflict_stale_result[0] != 200
            ):
                raise RuntimeError(
                    "legacy guide conflict fixture writes failed: "
                    f"{legacy_conflict_first_result!r} {legacy_conflict_stale_result!r}"
                )
            legacy_conflict_state = psql_scalar(
                pg_port,
                "select (select count(*) from public.portal_guide_lines "
                f"where user_id = '{USER_ID}' and id = '{ROW_GUIDE_LEGACY_CONFLICT}' "
                "and body = 'stale legacy overwrite') || '|' || "
                "(select count(*) from public.portal_member_sync_operations "
                f"where user_id = '{USER_ID}' and coll = 'portal_guide_lines' "
                f"and row_id = '{ROW_GUIDE_LEGACY_CONFLICT}')",
            )
            if legacy_conflict_state != "1|3":
                raise RuntimeError(
                    "legacy guide last-writer-wins reproduction did not converge to "
                    f"the stale write: {legacy_conflict_state}"
                )
            print(
                "wellness legacy guide last-writer-wins reproduction: "
                f"state={legacy_conflict_state}"
            )

            guide_create = conditional_guide_line_payload(
                OP_GUIDE_COND_CREATE, ROW_GUIDE_COND, "conditional guide line", None
            )
            guide_create_result = rpc(
                rest_port, token, "portal_guide_line_write", guide_create
            )
            if guide_create_result[0] != 200:
                raise RuntimeError(f"conditional guide line create failed: {guide_create_result!r}")
            guide_create_revision = int(guide_create_result[1]["revision"])
            exact_guide_create = rpc(
                rest_port, token, "portal_guide_line_write", guide_create
            )
            if exact_guide_create[0] != 200 or exact_guide_create[1] != guide_create_result[1]:
                raise RuntimeError(
                    "exact conditional guide line replay failed: "
                    f"{exact_guide_create!r} / {guide_create_result!r}"
                )
            altered_guide_create = conditional_guide_line_payload(
                OP_GUIDE_COND_CREATE, ROW_GUIDE_COND, "altered guide line", None
            )
            altered_guide_result = rpc(
                rest_port, token, "portal_guide_line_write", altered_guide_create
            )
            if not deleted_refusal(altered_guide_result, "key_conflict"):
                raise RuntimeError(
                    "altered conditional guide operation was not refused: "
                    f"{altered_guide_result!r}"
                )

            guide_race_a = conditional_guide_line_payload(
                OP_GUIDE_RACE_A,
                ROW_GUIDE_COND,
                "race guide one",
                guide_create_revision,
            )
            guide_race_b = conditional_guide_line_payload(
                OP_GUIDE_RACE_B,
                ROW_GUIDE_COND,
                "race guide two",
                guide_create_revision,
            )
            guide_race_a_result, guide_race_b_result = race_two(
                rest_port, token, "portal_guide_line_write", guide_race_a, guide_race_b
            )
            guide_race_successes = [
                result for result in (guide_race_a_result, guide_race_b_result) if result[0] == 200
            ]
            guide_race_conflicts = [
                result
                for result in (guide_race_a_result, guide_race_b_result)
                if deleted_refusal(result, "sync_conflict")
            ]
            if len(guide_race_successes) != 1 or len(guide_race_conflicts) != 1:
                raise RuntimeError(
                    "conditional guide same-base race did not admit exactly one write: "
                    f"{guide_race_a_result!r} / {guide_race_b_result!r}"
                )
            guide_race_state = psql_scalar(
                pg_port,
                "select row.sync_revision || '|' || row.body || '|' || "
                "(select count(*) from public.portal_member_sync_operations "
                f"where user_id = '{USER_ID}' and coll = 'portal_guide_lines' "
                f"and row_id = '{ROW_GUIDE_COND}') "
                "from public.portal_guide_lines row "
                f"where row.user_id = '{USER_ID}' and row.id = '{ROW_GUIDE_COND}'",
            )
            guide_race_revision = int(guide_race_successes[0][1]["revision"])
            if guide_race_revision <= guide_create_revision or not re.fullmatch(
                rf"{guide_race_revision}\|race guide (one|two)\|2", guide_race_state
            ):
                raise RuntimeError(
                    "conditional guide same-base race left invalid server state: "
                    f"{guide_race_state}"
                )
            print(
                "wellness conditional guide same-base race evidence: "
                f"state={guide_race_state}"
            )

            guide_update = conditional_guide_line_payload(
                OP_GUIDE_COND_UPDATE,
                ROW_GUIDE_COND,
                "conditional guide update",
                guide_race_revision,
            )
            guide_update_result = rpc(
                rest_port, token, "portal_guide_line_write", guide_update
            )
            if guide_update_result[0] != 200:
                raise RuntimeError(
                    f"correct-base conditional guide update failed: {guide_update_result!r}"
                )
            guide_update_revision = int(guide_update_result[1]["revision"])
            if guide_update_revision <= guide_create_revision:
                raise RuntimeError(
                    "conditional guide update did not advance the server revision: "
                    f"{guide_update_result!r}"
                )
            guide_altered_base = dict(guide_update)
            guide_altered_base["p_base_revision"] = guide_update_revision
            guide_altered_base_result = rpc(
                rest_port, token, "portal_guide_line_write", guide_altered_base
            )
            if not deleted_refusal(guide_altered_base_result, "key_conflict"):
                raise RuntimeError(
                    "base-only altered guide operation reuse was not refused: "
                    f"{guide_altered_base_result!r}"
                )
            guide_stale = conditional_guide_line_payload(
                OP_GUIDE_COND_STALE,
                ROW_GUIDE_COND,
                "stale guide overwrite",
                guide_create_revision,
            )
            guide_stale_result = rpc(
                rest_port, token, "portal_guide_line_write", guide_stale
            )
            if not deleted_refusal(guide_stale_result, "sync_conflict"):
                raise RuntimeError(
                    f"stale guide line update was not refused: {guide_stale_result!r}"
                )
            guide_unknown_base = conditional_guide_line_payload(
                OP_GUIDE_COND_UNKNOWN,
                ROW_GUIDE_COND,
                "unknown-base guide overwrite",
                None,
            )
            guide_unknown_base_result = rpc(
                rest_port, token, "portal_guide_line_write", guide_unknown_base
            )
            if not deleted_refusal(guide_unknown_base_result, "sync_conflict"):
                raise RuntimeError(
                    "unknown-base update of an existing guide line was not refused: "
                    f"{guide_unknown_base_result!r}"
                )
            guide_archive = conditional_guide_line_payload(
                OP_GUIDE_COND_ARCHIVE,
                ROW_GUIDE_COND,
                "conditional guide update",
                guide_update_revision,
                archived=True,
            )
            guide_archive_result = rpc(
                rest_port, token, "portal_guide_line_write", guide_archive
            )
            if guide_archive_result[0] != 200:
                raise RuntimeError(
                    f"correct-base conditional guide archive failed: {guide_archive_result!r}"
                )
            guide_state = psql_scalar(
                pg_port,
                "select (select count(*) from public.portal_guide_lines "
                f"where user_id = '{USER_ID}' and id = '{ROW_GUIDE_COND}' "
                "and body = 'conditional guide update' and archived_at is not null) || '|' || "
                "(select count(*) from public.portal_member_sync_operations "
                f"where user_id = '{USER_ID}' and coll = 'portal_guide_lines' "
                f"and row_id = '{ROW_GUIDE_COND}')",
            )
            if guide_state != "1|4":
                raise RuntimeError(
                    f"conditional guide row/receipt state failed: {guide_state}"
                )

            guide_cross_create = guide_line_payload(
                OP_GUIDE_CROSS_CREATE, ROW_GUIDE_CROSS, "legacy guide create"
            )
            guide_cross_create_result = rpc(
                rest_port, token, "portal_guide_line_write", guide_cross_create
            )
            if guide_cross_create_result[0] != 200:
                raise RuntimeError(f"legacy guide create failed: {guide_cross_create_result!r}")
            upgraded_guide_create_retry = dict(guide_cross_create)
            upgraded_guide_create_retry["p_base_revision"] = None
            upgraded_guide_create_result = rpc(
                rest_port, token, "portal_guide_line_write", upgraded_guide_create_retry
            )
            if (
                upgraded_guide_create_result[0] != 200
                or upgraded_guide_create_result[1] != guide_cross_create_result[1]
            ):
                raise RuntimeError(
                    "upgraded exact retry did not replay the legacy guide create receipt: "
                    f"{upgraded_guide_create_result!r} / {guide_cross_create_result!r}"
                )
            guide_cross_update = guide_line_payload(
                OP_GUIDE_CROSS_UPDATE, ROW_GUIDE_CROSS, "legacy guide update"
            )
            guide_cross_update_result = rpc(
                rest_port, token, "portal_guide_line_write", guide_cross_update
            )
            if guide_cross_update_result[0] != 200:
                raise RuntimeError(f"legacy guide update failed: {guide_cross_update_result!r}")
            upgraded_guide_update_retry = dict(guide_cross_update)
            upgraded_guide_update_retry["p_base_revision"] = int(
                guide_cross_create_result[1]["revision"]
            )
            upgraded_guide_update_result = rpc(
                rest_port, token, "portal_guide_line_write", upgraded_guide_update_retry
            )
            if (
                upgraded_guide_update_result[0] != 200
                or upgraded_guide_update_result[1] != guide_cross_update_result[1]
            ):
                raise RuntimeError(
                    "upgraded exact retry did not replay the legacy guide update receipt: "
                    f"{upgraded_guide_update_result!r} / {guide_cross_update_result!r}"
                )

            section_create = conditional_guide_section_payload(
                OP_GUIDE_SECTION_CREATE, True, None
            )
            section_create_result = rpc(
                rest_port, token, "portal_guide_section_write", section_create
            )
            if section_create_result[0] != 200:
                raise RuntimeError(
                    f"conditional guide section create failed: {section_create_result!r}"
                )
            section_create_revision = int(section_create_result[1]["revision"])
            exact_section_create = rpc(
                rest_port, token, "portal_guide_section_write", section_create
            )
            if exact_section_create[0] != 200 or exact_section_create[1] != section_create_result[1]:
                raise RuntimeError(
                    "exact conditional guide section replay failed: "
                    f"{exact_section_create!r} / {section_create_result!r}"
                )
            altered_section_create = conditional_guide_section_payload(
                OP_GUIDE_SECTION_CREATE, False, None
            )
            altered_section_result = rpc(
                rest_port, token, "portal_guide_section_write", altered_section_create
            )
            if not deleted_refusal(altered_section_result, "key_conflict"):
                raise RuntimeError(
                    "altered conditional guide section operation was not refused: "
                    f"{altered_section_result!r}"
                )
            section_update = conditional_guide_section_payload(
                OP_GUIDE_SECTION_UPDATE, False, section_create_revision
            )
            section_update_result = rpc(
                rest_port, token, "portal_guide_section_write", section_update
            )
            if section_update_result[0] != 200:
                raise RuntimeError(
                    f"correct-base conditional guide section update failed: {section_update_result!r}"
                )
            section_altered_base = dict(section_update)
            section_altered_base["p_base_revision"] = int(section_update_result[1]["revision"])
            section_altered_base_result = rpc(
                rest_port, token, "portal_guide_section_write", section_altered_base
            )
            if not deleted_refusal(section_altered_base_result, "key_conflict"):
                raise RuntimeError(
                    "base-only altered guide section operation reuse was not refused: "
                    f"{section_altered_base_result!r}"
                )
            section_unknown_base = conditional_guide_section_payload(
                OP_GUIDE_SECTION_UNKNOWN, True, None
            )
            section_unknown_base_result = rpc(
                rest_port, token, "portal_guide_section_write", section_unknown_base
            )
            if not deleted_refusal(section_unknown_base_result, "sync_conflict"):
                raise RuntimeError(
                    "unknown-base update of an existing guide section was not refused: "
                    f"{section_unknown_base_result!r}"
                )
            section_stale = conditional_guide_section_payload(
                OP_GUIDE_SECTION_STALE, True, section_create_revision
            )
            section_stale_result = rpc(
                rest_port, token, "portal_guide_section_write", section_stale
            )
            if not deleted_refusal(section_stale_result, "sync_conflict"):
                raise RuntimeError(
                    f"stale guide section update was not refused: {section_stale_result!r}"
                )
            section_state = psql_scalar(
                pg_port,
                "select (select count(*) from public.portal_guide_sections "
                f"where user_id = '{USER_ID}' and section = 's1' and mira_shared_at is null) || '|' || "
                "(select count(*) from public.portal_member_sync_operations "
                f"where user_id = '{USER_ID}' and coll = 'portal_guide_sections' "
                "and row_id = 's1')",
            )
            if section_state != "1|2":
                raise RuntimeError(
                    f"conditional guide section row/receipt state failed: {section_state}"
                )

            section_cross_create = guide_section_payload(OP_GUIDE_SECTION_CROSS_CREATE, True, "s2")
            section_cross_create_result = rpc(
                rest_port, token, "portal_guide_section_write", section_cross_create
            )
            if section_cross_create_result[0] != 200:
                raise RuntimeError(
                    f"legacy guide section create failed: {section_cross_create_result!r}"
                )
            upgraded_section_create_retry = dict(section_cross_create)
            upgraded_section_create_retry["p_base_revision"] = None
            upgraded_section_create_result = rpc(
                rest_port, token, "portal_guide_section_write", upgraded_section_create_retry
            )
            if (
                upgraded_section_create_result[0] != 200
                or upgraded_section_create_result[1] != section_cross_create_result[1]
            ):
                raise RuntimeError(
                    "upgraded exact retry did not replay the legacy guide section create receipt: "
                    f"{upgraded_section_create_result!r} / {section_cross_create_result!r}"
                )
            print(
                "wellness conditional guide write evidence: "
                f"line={guide_state} section={section_state}"
            )

            habit_legacy_create = habit_payload(
                OP_HABIT_LEGACY_CONFLICT_CREATE,
                ROW_HABIT_LEGACY_CONFLICT,
                "legacy conflict habit",
            )
            habit_legacy_create_result = rpc(
                rest_port, token, "portal_habit_sync_write", habit_legacy_create
            )
            if habit_legacy_create_result[0] != 200:
                raise RuntimeError(
                    f"legacy habit conflict fixture create failed: {habit_legacy_create_result!r}"
                )
            habit_legacy_first = habit_payload(
                OP_HABIT_LEGACY_CONFLICT_FIRST,
                ROW_HABIT_LEGACY_CONFLICT,
                "legacy conflict habit",
                small="first admitted habit edit",
            )
            habit_legacy_first_result = rpc(
                rest_port, token, "portal_habit_sync_write", habit_legacy_first
            )
            habit_legacy_stale = habit_payload(
                OP_HABIT_LEGACY_CONFLICT_STALE,
                ROW_HABIT_LEGACY_CONFLICT,
                "legacy conflict habit",
                small="stale habit overwrite",
            )
            habit_legacy_stale_result = rpc(
                rest_port, token, "portal_habit_sync_write", habit_legacy_stale
            )
            if habit_legacy_first_result[0] != 200 or habit_legacy_stale_result[0] != 200:
                raise RuntimeError(
                    "legacy habit conflict fixture writes failed: "
                    f"{habit_legacy_first_result!r} {habit_legacy_stale_result!r}"
                )
            habit_legacy_state = psql_scalar(
                pg_port,
                "select (select count(*) from public.portal_habits "
                f"where user_id = '{USER_ID}' and id = '{ROW_HABIT_LEGACY_CONFLICT}' "
                "and small_version = 'stale habit overwrite') || '|' || "
                "(select count(*) from public.portal_member_sync_operations "
                f"where user_id = '{USER_ID}' and coll = 'portal_habits' "
                f"and row_id = '{ROW_HABIT_LEGACY_CONFLICT}')",
            )
            if habit_legacy_state != "1|3":
                raise RuntimeError(
                    "legacy habit last-writer-wins reproduction did not converge to "
                    f"the stale write: {habit_legacy_state}"
                )
            print(
                "wellness legacy habit last-writer-wins reproduction: "
                f"state={habit_legacy_state}"
            )

            habit_create = conditional_habit_payload(
                OP_HABIT_COND_CREATE, ROW_HABIT_COND, "conditional habit", None
            )
            habit_create_result = rpc(rest_port, token, "portal_habit_sync_write", habit_create)
            if habit_create_result[0] != 200:
                raise RuntimeError(f"conditional habit create failed: {habit_create_result!r}")
            habit_create_revision = int(habit_create_result[1]["revision"])
            exact_habit_create = rpc(rest_port, token, "portal_habit_sync_write", habit_create)
            if exact_habit_create[0] != 200 or exact_habit_create[1] != habit_create_result[1]:
                raise RuntimeError(
                    "exact conditional habit replay failed: "
                    f"{exact_habit_create!r} / {habit_create_result!r}"
                )
            altered_habit_create = conditional_habit_payload(
                OP_HABIT_COND_CREATE, ROW_HABIT_COND, "altered habit", None
            )
            altered_habit_result = rpc(
                rest_port, token, "portal_habit_sync_write", altered_habit_create
            )
            if not deleted_refusal(altered_habit_result, "key_conflict"):
                raise RuntimeError(
                    f"altered conditional habit operation was not refused: {altered_habit_result!r}"
                )

            habit_race_a = conditional_habit_payload(
                OP_HABIT_RACE_A,
                ROW_HABIT_COND,
                "conditional habit",
                habit_create_revision,
                small="race habit one",
            )
            habit_race_b = conditional_habit_payload(
                OP_HABIT_RACE_B,
                ROW_HABIT_COND,
                "conditional habit",
                habit_create_revision,
                small="race habit two",
            )
            habit_race_a_result, habit_race_b_result = race_two(
                rest_port, token, "portal_habit_sync_write", habit_race_a, habit_race_b
            )
            habit_race_successes = [
                result for result in (habit_race_a_result, habit_race_b_result) if result[0] == 200
            ]
            habit_race_conflicts = [
                result
                for result in (habit_race_a_result, habit_race_b_result)
                if deleted_refusal(result, "sync_conflict")
            ]
            if len(habit_race_successes) != 1 or len(habit_race_conflicts) != 1:
                raise RuntimeError(
                    "conditional habit same-base race did not admit exactly one write: "
                    f"{habit_race_a_result!r} / {habit_race_b_result!r}"
                )
            habit_race_revision = int(habit_race_successes[0][1]["revision"])
            habit_race_state = psql_scalar(
                pg_port,
                "select row.sync_revision || '|' || row.small_version || '|' || "
                "(select count(*) from public.portal_member_sync_operations "
                f"where user_id = '{USER_ID}' and coll = 'portal_habits' "
                f"and row_id = '{ROW_HABIT_COND}') "
                "from public.portal_habits row "
                f"where row.user_id = '{USER_ID}' and row.id = '{ROW_HABIT_COND}'",
            )
            if habit_race_revision <= habit_create_revision or not re.fullmatch(
                rf"{habit_race_revision}\|race habit (one|two)\|2", habit_race_state
            ):
                raise RuntimeError(
                    "conditional habit same-base race left invalid server state: "
                    f"{habit_race_state}"
                )
            print(
                "wellness conditional habit same-base race evidence: "
                f"state={habit_race_state}"
            )

            habit_update = conditional_habit_payload(
                OP_HABIT_COND_UPDATE,
                ROW_HABIT_COND,
                "conditional habit",
                habit_race_revision,
                small="conditional small version",
            )
            habit_update_result = rpc(rest_port, token, "portal_habit_sync_write", habit_update)
            if habit_update_result[0] != 200:
                raise RuntimeError(
                    f"correct-base conditional habit update failed: {habit_update_result!r}"
                )
            habit_update_revision = int(habit_update_result[1]["revision"])
            if habit_update_revision <= habit_race_revision:
                raise RuntimeError(
                    "conditional habit update did not advance the server revision: "
                    f"{habit_update_result!r}"
                )
            habit_altered_base = dict(habit_update)
            habit_altered_base["p_base_revision"] = habit_update_revision
            habit_altered_base_result = rpc(
                rest_port, token, "portal_habit_sync_write", habit_altered_base
            )
            if not deleted_refusal(habit_altered_base_result, "key_conflict"):
                raise RuntimeError(
                    "base-only altered habit operation reuse was not refused: "
                    f"{habit_altered_base_result!r}"
                )
            habit_stale = conditional_habit_payload(
                OP_HABIT_COND_STALE,
                ROW_HABIT_COND,
                "conditional habit",
                habit_create_revision,
                small="stale habit overwrite",
            )
            habit_stale_result = rpc(rest_port, token, "portal_habit_sync_write", habit_stale)
            if not deleted_refusal(habit_stale_result, "sync_conflict"):
                raise RuntimeError(f"stale habit update was not refused: {habit_stale_result!r}")
            habit_unknown = conditional_habit_payload(
                OP_HABIT_COND_UNKNOWN,
                ROW_HABIT_COND,
                "conditional habit",
                None,
                small="unknown-base habit overwrite",
            )
            habit_unknown_result = rpc(rest_port, token, "portal_habit_sync_write", habit_unknown)
            if not deleted_refusal(habit_unknown_result, "sync_conflict"):
                raise RuntimeError(
                    "unknown-base update of an existing habit was not refused: "
                    f"{habit_unknown_result!r}"
                )
            habit_archive = conditional_habit_payload(
                OP_HABIT_COND_ARCHIVE,
                ROW_HABIT_COND,
                "conditional habit",
                habit_update_revision,
                small="conditional small version",
                archived=True,
            )
            habit_archive_result = rpc(rest_port, token, "portal_habit_sync_write", habit_archive)
            if habit_archive_result[0] != 200:
                raise RuntimeError(
                    f"correct-base conditional habit archive failed: {habit_archive_result!r}"
                )
            habit_state = psql_scalar(
                pg_port,
                "select (select count(*) from public.portal_habits "
                f"where user_id = '{USER_ID}' and id = '{ROW_HABIT_COND}' "
                "and small_version = 'conditional small version' and archived_at is not null) || '|' || "
                "(select count(*) from public.portal_member_sync_operations "
                f"where user_id = '{USER_ID}' and coll = 'portal_habits' "
                f"and row_id = '{ROW_HABIT_COND}')",
            )
            if habit_state != "1|4":
                raise RuntimeError(f"conditional habit row/receipt state failed: {habit_state}")

            habit_cross_create = habit_payload(
                OP_HABIT_CROSS_CREATE, ROW_HABIT_CROSS, "legacy habit"
            )
            habit_cross_create_result = rpc(
                rest_port, token, "portal_habit_sync_write", habit_cross_create
            )
            if habit_cross_create_result[0] != 200:
                raise RuntimeError(f"legacy habit create failed: {habit_cross_create_result!r}")
            upgraded_habit_create_retry = dict(habit_cross_create)
            upgraded_habit_create_retry["p_base_revision"] = None
            upgraded_habit_create_result = rpc(
                rest_port, token, "portal_habit_sync_write", upgraded_habit_create_retry
            )
            if (
                upgraded_habit_create_result[0] != 200
                or upgraded_habit_create_result[1] != habit_cross_create_result[1]
            ):
                raise RuntimeError(
                    "upgraded exact retry did not replay the legacy habit create receipt: "
                    f"{upgraded_habit_create_result!r} / {habit_cross_create_result!r}"
                )
            habit_cross_update = habit_payload(
                OP_HABIT_CROSS_UPDATE,
                ROW_HABIT_CROSS,
                "legacy habit",
                small="legacy small version",
            )
            habit_cross_update_result = rpc(
                rest_port, token, "portal_habit_sync_write", habit_cross_update
            )
            if habit_cross_update_result[0] != 200:
                raise RuntimeError(f"legacy habit update failed: {habit_cross_update_result!r}")
            upgraded_habit_update_retry = dict(habit_cross_update)
            upgraded_habit_update_retry["p_base_revision"] = int(
                habit_cross_create_result[1]["revision"]
            )
            upgraded_habit_update_result = rpc(
                rest_port, token, "portal_habit_sync_write", upgraded_habit_update_retry
            )
            if (
                upgraded_habit_update_result[0] != 200
                or upgraded_habit_update_result[1] != habit_cross_update_result[1]
            ):
                raise RuntimeError(
                    "upgraded exact retry did not replay the legacy habit update receipt: "
                    f"{upgraded_habit_update_result!r} / {habit_cross_update_result!r}"
                )
            print(f"wellness conditional habit write evidence: state={habit_state}")

            tick_habit_create = habit_payload(
                OP_TICK_HABIT_CREATE, ROW_TICK_HABIT, "tick fixture habit"
            )
            tick_habit_create_result = rpc(
                rest_port, token, "portal_habit_sync_write", tick_habit_create
            )
            if tick_habit_create_result[0] != 200:
                raise RuntimeError(
                    f"tick fixture habit create failed: {tick_habit_create_result!r}"
                )

            tick_legacy_first = habit_tick_payload(
                OP_TICK_LEGACY_FIRST, ROW_TICK_HABIT, TICK_LEGACY_DAY, True
            )
            tick_legacy_first_result = rpc(
                rest_port, token, "portal_habit_tick_write", tick_legacy_first
            )
            tick_legacy_untick = habit_tick_payload(
                OP_TICK_LEGACY_UNTICK, ROW_TICK_HABIT, TICK_LEGACY_DAY, False
            )
            tick_legacy_untick_result = rpc(
                rest_port, token, "portal_habit_tick_write", tick_legacy_untick
            )
            tick_legacy_stale = habit_tick_payload(
                OP_TICK_LEGACY_STALE, ROW_TICK_HABIT, TICK_LEGACY_DAY, True
            )
            tick_legacy_stale_result = rpc(
                rest_port, token, "portal_habit_tick_write", tick_legacy_stale
            )
            if (
                tick_legacy_first_result[0] != 200
                or tick_legacy_untick_result[0] != 200
                or tick_legacy_stale_result[0] != 200
            ):
                raise RuntimeError(
                    "legacy tick conflict fixture writes failed: "
                    f"{tick_legacy_first_result!r} {tick_legacy_untick_result!r} "
                    f"{tick_legacy_stale_result!r}"
                )
            tick_legacy_state = psql_scalar(
                pg_port,
                "select (select count(*) from public.portal_habit_logs "
                f"where user_id = '{USER_ID}' and habit_id = '{ROW_TICK_HABIT}' "
                f"and day = '{TICK_LEGACY_DAY}') || '|' || "
                "(select present::int from public.portal_habit_log_states "
                f"where user_id = '{USER_ID}' and habit_id = '{ROW_TICK_HABIT}' "
                f"and day = '{TICK_LEGACY_DAY}') || '|' || "
                f"({tick_receipt_count_sql(USER_ID, ROW_TICK_HABIT, TICK_LEGACY_DAY)})",
            )
            if tick_legacy_state != "1|1|3":
                raise RuntimeError(
                    "legacy tick last-writer-wins reproduction did not converge to "
                    f"the stale retick: {tick_legacy_state}"
                )
            print(
                "wellness legacy habit-tick last-writer-wins reproduction: "
                f"state={tick_legacy_state}"
            )

            tick_create = conditional_habit_tick_payload(
                OP_TICK_COND_CREATE, ROW_TICK_HABIT, TICK_COND_DAY, True, None
            )
            tick_create_result = rpc(
                rest_port, token, "portal_habit_tick_write", tick_create
            )
            if tick_create_result[0] != 200:
                raise RuntimeError(f"conditional habit tick create failed: {tick_create_result!r}")
            tick_create_revision = int(tick_create_result[1]["revision"])
            exact_tick_create = rpc(rest_port, token, "portal_habit_tick_write", tick_create)
            if exact_tick_create[0] != 200 or exact_tick_create[1] != tick_create_result[1]:
                raise RuntimeError(
                    "exact conditional habit-tick replay failed: "
                    f"{exact_tick_create!r} / {tick_create_result!r}"
                )
            altered_tick_create = conditional_habit_tick_payload(
                OP_TICK_COND_CREATE, ROW_TICK_HABIT, TICK_COND_DAY, False, None
            )
            altered_tick_result = rpc(
                rest_port, token, "portal_habit_tick_write", altered_tick_create
            )
            if not deleted_refusal(altered_tick_result, "key_conflict"):
                raise RuntimeError(
                    "altered conditional habit-tick operation was not refused: "
                    f"{altered_tick_result!r}"
                )

            tick_race_a = conditional_habit_tick_payload(
                OP_TICK_COND_RACE_A,
                ROW_TICK_HABIT,
                TICK_COND_DAY,
                False,
                tick_create_revision,
            )
            tick_race_b = conditional_habit_tick_payload(
                OP_TICK_COND_RACE_B,
                ROW_TICK_HABIT,
                TICK_COND_DAY,
                False,
                tick_create_revision,
            )
            tick_race_a_result, tick_race_b_result = race_two(
                rest_port, token, "portal_habit_tick_write", tick_race_a, tick_race_b
            )
            tick_race_successes = [
                result for result in (tick_race_a_result, tick_race_b_result) if result[0] == 200
            ]
            tick_race_conflicts = [
                result
                for result in (tick_race_a_result, tick_race_b_result)
                if deleted_refusal(result, "sync_conflict")
            ]
            if len(tick_race_successes) != 1 or len(tick_race_conflicts) != 1:
                raise RuntimeError(
                    "conditional habit-tick same-base race did not admit exactly one write: "
                    f"{tick_race_a_result!r} / {tick_race_b_result!r}"
                )
            tick_race_revision = int(tick_race_successes[0][1]["revision"])
            if tick_race_revision <= tick_create_revision:
                raise RuntimeError(
                    "conditional habit-tick race did not advance the state revision: "
                    f"{tick_race_successes[0]!r}"
                )
            print(
                "wellness conditional habit-tick same-base race evidence: "
                f"revision={tick_race_revision}"
            )

            tick_retick = conditional_habit_tick_payload(
                OP_TICK_COND_RETICK,
                ROW_TICK_HABIT,
                TICK_COND_DAY,
                True,
                tick_race_revision,
            )
            tick_retick_result = rpc(rest_port, token, "portal_habit_tick_write", tick_retick)
            if tick_retick_result[0] != 200:
                raise RuntimeError(
                    f"correct-base conditional habit retick failed: {tick_retick_result!r}"
                )
            tick_retick_revision = int(tick_retick_result[1]["revision"])
            exact_tick_retick = rpc(rest_port, token, "portal_habit_tick_write", tick_retick)
            if exact_tick_retick[0] != 200 or exact_tick_retick[1] != tick_retick_result[1]:
                raise RuntimeError(
                    "exact conditional habit retick replay failed: "
                    f"{exact_tick_retick!r} / {tick_retick_result!r}"
                )
            tick_altered_base = dict(tick_retick)
            tick_altered_base["p_base_revision"] = tick_retick_revision
            tick_altered_base_result = rpc(
                rest_port, token, "portal_habit_tick_write", tick_altered_base
            )
            if not deleted_refusal(tick_altered_base_result, "key_conflict"):
                raise RuntimeError(
                    "base-only altered habit-tick operation reuse was not refused: "
                    f"{tick_altered_base_result!r}"
                )
            tick_stale = conditional_habit_tick_payload(
                OP_TICK_COND_STALE,
                ROW_TICK_HABIT,
                TICK_COND_DAY,
                False,
                tick_create_revision,
            )
            tick_stale_result = rpc(rest_port, token, "portal_habit_tick_write", tick_stale)
            if not deleted_refusal(tick_stale_result, "sync_conflict"):
                raise RuntimeError(
                    f"stale habit untick was not refused: {tick_stale_result!r}"
                )
            tick_unknown = conditional_habit_tick_payload(
                OP_TICK_COND_UNKNOWN,
                ROW_TICK_HABIT,
                TICK_COND_DAY,
                False,
                None,
            )
            tick_unknown_result = rpc(rest_port, token, "portal_habit_tick_write", tick_unknown)
            if not deleted_refusal(tick_unknown_result, "sync_conflict"):
                raise RuntimeError(
                    "unknown-base update of an existing habit-tick state was not refused: "
                    f"{tick_unknown_result!r}"
                )
            tick_final_untick = conditional_habit_tick_payload(
                OP_TICK_COND_STALE,
                ROW_TICK_HABIT,
                TICK_COND_DAY,
                False,
                tick_retick_revision,
            )
            # The corrected final untick is a new operation identity, not a
            # base-altered reuse of either refused attempt.
            tick_final_untick["p_operation_id"] = OP_TICK_COND_FINAL
            tick_final_untick_result = rpc(
                rest_port, token, "portal_habit_tick_write", tick_final_untick
            )
            if tick_final_untick_result[0] != 200:
                raise RuntimeError(
                    "correct-base final habit untick failed: "
                    f"{tick_final_untick_result!r}"
                )
            tick_state = psql_scalar(
                pg_port,
                "select (select present::int from public.portal_habit_log_states "
                f"where user_id = '{USER_ID}' and habit_id = '{ROW_TICK_HABIT}' "
                f"and day = '{TICK_COND_DAY}') || '|' || "
                f"({tick_receipt_count_sql(USER_ID, ROW_TICK_HABIT, TICK_COND_DAY)})",
            )
            if tick_state != "0|4":
                raise RuntimeError(f"conditional habit-tick state/receipt state failed: {tick_state}")

            tick_never = conditional_habit_tick_payload(
                OP_TICK_NEVER_PRESENT, ROW_TICK_HABIT, TICK_NEVER_DAY, False, None
            )
            tick_never_result = rpc(rest_port, token, "portal_habit_tick_write", tick_never)
            if tick_never_result[0] != 200:
                raise RuntimeError(
                    f"never-present conditional habit untick failed: {tick_never_result!r}"
                )
            tick_never_state = psql_scalar(
                pg_port,
                "select (select count(*) from public.portal_habit_logs "
                f"where user_id = '{USER_ID}' and habit_id = '{ROW_TICK_HABIT}' "
                f"and day = '{TICK_NEVER_DAY}') || '|' || "
                "(select present::int from public.portal_habit_log_states "
                f"where user_id = '{USER_ID}' and habit_id = '{ROW_TICK_HABIT}' "
                f"and day = '{TICK_NEVER_DAY}')",
            )
            if tick_never_state != "0|0":
                raise RuntimeError(
                    f"never-present habit untick did not retain absent authority: {tick_never_state}"
                )

            tick_legacy_upgrade = habit_tick_payload(
                OP_TICK_LEGACY_UPGRADED, ROW_TICK_HABIT, TICK_UPGRADED_DAY, True
            )
            tick_legacy_upgrade_result = rpc(
                rest_port, token, "portal_habit_tick_write", tick_legacy_upgrade
            )
            if tick_legacy_upgrade_result[0] != 200:
                raise RuntimeError(
                    f"legacy habit-tick upgraded-retry fixture failed: {tick_legacy_upgrade_result!r}"
                )
            tick_upgraded_retry = dict(tick_legacy_upgrade)
            tick_upgraded_retry["p_base_revision"] = None
            tick_upgraded_result = rpc(
                rest_port, token, "portal_habit_tick_write", tick_upgraded_retry
            )
            if (
                tick_upgraded_result[0] != 200
                or tick_upgraded_result[1] != tick_legacy_upgrade_result[1]
            ):
                raise RuntimeError(
                    "upgraded exact retry did not replay the legacy habit-tick receipt: "
                    f"{tick_upgraded_result!r} / {tick_legacy_upgrade_result!r}"
                )

            direct_tick_insert = rest_write(
                rest_port,
                token,
                "POST",
                "portal_habit_logs",
                {"habit_id": ROW_TICK_HABIT, "day": TICK_DIRECT_DAY},
            )
            if direct_tick_insert[0] not in (200, 201):
                raise RuntimeError(f"direct legacy habit tick insert failed: {direct_tick_insert!r}")
            direct_tick_present = psql_scalar(
                pg_port,
                "select present::int from public.portal_habit_log_states "
                f"where user_id = '{USER_ID}' and habit_id = '{ROW_TICK_HABIT}' "
                f"and day = '{TICK_DIRECT_DAY}'",
            )
            if direct_tick_present != "1":
                raise RuntimeError(
                    f"direct legacy habit tick insert did not maintain state: {direct_tick_present}"
                )
            direct_tick_delete = rest_write(
                rest_port,
                token,
                "DELETE",
                f"portal_habit_logs?habit_id=eq.{ROW_TICK_HABIT}&day=eq.{TICK_DIRECT_DAY}",
            )
            if direct_tick_delete[0] not in (200, 204):
                raise RuntimeError(f"direct legacy habit untick delete failed: {direct_tick_delete!r}")
            direct_tick_absent = psql_scalar(
                pg_port,
                "select present::int from public.portal_habit_log_states "
                f"where user_id = '{USER_ID}' and habit_id = '{ROW_TICK_HABIT}' "
                f"and day = '{TICK_DIRECT_DAY}'",
            )
            if direct_tick_absent != "0":
                raise RuntimeError(
                    f"direct legacy habit untick did not maintain absent state: {direct_tick_absent}"
                )
            print(f"wellness conditional habit-tick write evidence: state={tick_state}")

            legacy_checkin_create = checkin_payload(
                OP_CHECKIN_LEGACY_CONFLICT_CREATE,
                CHECKIN_LEGACY_CONFLICT_DAY,
                2,
                "legacy initial content",
            )
            legacy_checkin_create_result = rpc(
                rest_port, token, "portal_checkin_sync_write", legacy_checkin_create
            )
            if legacy_checkin_create_result[0] != 200:
                raise RuntimeError(
                    f"legacy check-in conflict fixture create failed: {legacy_checkin_create_result!r}"
                )
            legacy_checkin_first = checkin_payload(
                OP_CHECKIN_LEGACY_CONFLICT_FIRST,
                CHECKIN_LEGACY_CONFLICT_DAY,
                3,
                "legacy first overwrite",
            )
            legacy_checkin_stale = checkin_payload(
                OP_CHECKIN_LEGACY_CONFLICT_STALE,
                CHECKIN_LEGACY_CONFLICT_DAY,
                5,
                "legacy stale overwrite",
            )
            legacy_checkin_results = race_actions(
                lambda: rpc(rest_port, token, "portal_checkin_sync_write", legacy_checkin_first),
                lambda: rpc(rest_port, token, "portal_checkin_sync_write", legacy_checkin_stale),
            )
            if any(result[0] != 200 for result in legacy_checkin_results):
                raise RuntimeError(
                    "legacy check-in compatibility race did not preserve unconditional behavior: "
                    f"{legacy_checkin_results!r}"
                )
            legacy_checkin_state = psql_scalar(
                pg_port,
                "select (select count(*) from public.portal_checkins "
                f"where user_id = '{USER_ID}' and day = '{CHECKIN_LEGACY_CONFLICT_DAY}') || '|' || "
                "(select count(*) from public.portal_member_sync_operations "
                f"where user_id = '{USER_ID}' and coll = 'portal_checkins' "
                f"and row_id = '{CHECKIN_LEGACY_CONFLICT_DAY}')",
            )
            if legacy_checkin_state != "1|3":
                raise RuntimeError(
                    f"legacy check-in last-writer-wins reproduction failed: {legacy_checkin_state}"
                )
            print(f"wellness legacy check-in last-writer-wins reproduction: state={legacy_checkin_state}")

            checkin_create = conditional_checkin_payload(
                OP_CHECKIN_COND_CREATE,
                CHECKIN_COND_DAY,
                2,
                "conditional content create",
                None,
            )
            checkin_create_result = rpc(
                rest_port, token, "portal_checkin_sync_write", checkin_create
            )
            if checkin_create_result[0] != 200:
                raise RuntimeError(
                    f"conditional check-in content create failed: {checkin_create_result!r}"
                )
            checkin_create_revision = int(checkin_create_result[1]["revision"])
            exact_checkin_create = rpc(
                rest_port, token, "portal_checkin_sync_write", checkin_create
            )
            if (
                exact_checkin_create[0] != 200
                or exact_checkin_create[1] != checkin_create_result[1]
            ):
                raise RuntimeError(
                    "exact conditional check-in replay failed: "
                    f"{exact_checkin_create!r} / {checkin_create_result!r}"
                )
            checkin_altered_base = dict(checkin_create)
            checkin_altered_base["p_base_revision"] = checkin_create_revision
            checkin_altered_base_result = rpc(
                rest_port, token, "portal_checkin_sync_write", checkin_altered_base
            )
            if not deleted_refusal(checkin_altered_base_result, "key_conflict"):
                raise RuntimeError(
                    "base-only altered check-in operation reuse was not refused: "
                    f"{checkin_altered_base_result!r}"
                )

            mode_create = conditional_day_mode_payload(
                OP_MODE_COND_CREATE, CHECKIN_COND_DAY, "low", None
            )
            mode_create_result = rpc(rest_port, token, "portal_checkin_mode_write", mode_create)
            if mode_create_result[0] != 200:
                raise RuntimeError(f"conditional day-mode create failed: {mode_create_result!r}")
            mode_create_revision = int(mode_create_result[1]["revision"])

            # The independent mode revision must not invalidate the content
            # base even though both queues share one physical row.
            checkin_update = conditional_checkin_payload(
                OP_CHECKIN_COND_UPDATE,
                CHECKIN_COND_DAY,
                3,
                "conditional content update",
                checkin_create_revision,
            )
            checkin_update_result = rpc(
                rest_port, token, "portal_checkin_sync_write", checkin_update
            )
            if checkin_update_result[0] != 200:
                raise RuntimeError(
                    "correct-base check-in update after an independent mode write failed: "
                    f"{checkin_update_result!r}"
                )
            checkin_update_revision = int(checkin_update_result[1]["revision"])
            if checkin_update_revision <= checkin_create_revision:
                raise RuntimeError(
                    f"check-in update did not advance the content revision: {checkin_update_result!r}"
                )
            checkin_stale = conditional_checkin_payload(
                OP_CHECKIN_COND_STALE,
                CHECKIN_COND_DAY,
                5,
                "stale content overwrite",
                checkin_create_revision,
            )
            checkin_stale_result = rpc(
                rest_port, token, "portal_checkin_sync_write", checkin_stale
            )
            if not deleted_refusal(checkin_stale_result, "sync_conflict"):
                raise RuntimeError(
                    f"stale check-in content write was not refused: {checkin_stale_result!r}"
                )
            checkin_unknown = conditional_checkin_payload(
                OP_CHECKIN_COND_UNKNOWN,
                CHECKIN_COND_DAY,
                5,
                "unknown content overwrite",
                None,
            )
            checkin_unknown_result = rpc(
                rest_port, token, "portal_checkin_sync_write", checkin_unknown
            )
            if not deleted_refusal(checkin_unknown_result, "sync_conflict"):
                raise RuntimeError(
                    "unknown-base update of existing check-in content was not refused: "
                    f"{checkin_unknown_result!r}"
                )

            mode_update = conditional_day_mode_payload(
                OP_MODE_COND_UPDATE,
                CHECKIN_COND_DAY,
                "steady",
                mode_create_revision,
            )
            mode_update_result = rpc(rest_port, token, "portal_checkin_mode_write", mode_update)
            if mode_update_result[0] != 200:
                raise RuntimeError(f"correct-base day-mode update failed: {mode_update_result!r}")
            mode_update_revision = int(mode_update_result[1]["revision"])
            mode_stale = conditional_day_mode_payload(
                OP_MODE_COND_STALE,
                CHECKIN_COND_DAY,
                "full",
                mode_create_revision,
            )
            mode_stale_result = rpc(rest_port, token, "portal_checkin_mode_write", mode_stale)
            if not deleted_refusal(mode_stale_result, "sync_conflict"):
                raise RuntimeError(f"stale day-mode write was not refused: {mode_stale_result!r}")
            checkin_group_state = psql_scalar(
                pg_port,
                "select (select mood from public.portal_checkins "
                f"where user_id = '{USER_ID}' and day = '{CHECKIN_COND_DAY}') || '|' || "
                "(select coalesce(day_mode, '') from public.portal_checkins "
                f"where user_id = '{USER_ID}' and day = '{CHECKIN_COND_DAY}') || '|' || "
                "(select (content_revision is not null)::int from public.portal_checkin_sync_states "
                f"where user_id = '{USER_ID}' and day = '{CHECKIN_COND_DAY}') || '|' || "
                "(select (mode_revision is not null)::int from public.portal_checkin_sync_states "
                f"where user_id = '{USER_ID}' and day = '{CHECKIN_COND_DAY}')",
            )
            if checkin_group_state != "3|steady|1|1":
                raise RuntimeError(
                    f"independent check-in column-group state failed: {checkin_group_state}"
                )

            mode_only_create = conditional_day_mode_payload(
                OP_MODE_ONLY_CREATE, CHECKIN_MODE_ONLY_DAY, "low", None
            )
            mode_only_create_result = rpc(
                rest_port, token, "portal_checkin_mode_write", mode_only_create
            )
            if mode_only_create_result[0] != 200:
                raise RuntimeError(
                    f"mode-only check-in create failed: {mode_only_create_result!r}"
                )
            mode_only_revision = int(mode_only_create_result[1]["revision"])
            mode_only_clear = conditional_day_mode_payload(
                OP_MODE_ONLY_CLEAR,
                CHECKIN_MODE_ONLY_DAY,
                None,
                mode_only_revision,
            )
            mode_only_clear_result = rpc(
                rest_port, token, "portal_checkin_mode_write", mode_only_clear
            )
            if mode_only_clear_result[0] != 200:
                raise RuntimeError(
                    f"correct-base mode-only clear failed: {mode_only_clear_result!r}"
                )
            mode_only_unknown_reset = conditional_day_mode_payload(
                OP_MODE_ONLY_UNKNOWN_RESET,
                CHECKIN_MODE_ONLY_DAY,
                "full",
                None,
            )
            mode_only_unknown_reset_result = rpc(
                rest_port, token, "portal_checkin_mode_write", mode_only_unknown_reset
            )
            if not deleted_refusal(mode_only_unknown_reset_result, "sync_conflict"):
                raise RuntimeError(
                    "unknown-base reset after a mode-only clear was not refused: "
                    f"{mode_only_unknown_reset_result!r}"
                )
            mode_only_state = psql_scalar(
                pg_port,
                "select (select count(*) from public.portal_checkins "
                f"where user_id = '{USER_ID}' and day = '{CHECKIN_MODE_ONLY_DAY}') || '|' || "
                "(select (mode_revision is not null)::int from public.portal_checkin_sync_states "
                f"where user_id = '{USER_ID}' and day = '{CHECKIN_MODE_ONLY_DAY}')",
            )
            if mode_only_state != "0|1":
                raise RuntimeError(
                    f"cleared mode-only absent authority was not retained: {mode_only_state}"
                )

            legacy_checkin = checkin_payload(
                OP_CHECKIN_LEGACY_UPGRADED,
                CHECKIN_UPGRADED_DAY,
                2,
                "legacy check-in retry",
            )
            legacy_checkin_result = rpc(
                rest_port, token, "portal_checkin_sync_write", legacy_checkin
            )
            if legacy_checkin_result[0] != 200:
                raise RuntimeError(f"legacy check-in fixture failed: {legacy_checkin_result!r}")
            upgraded_checkin_retry = dict(legacy_checkin)
            upgraded_checkin_retry["p_base_revision"] = None
            upgraded_checkin_result = rpc(
                rest_port, token, "portal_checkin_sync_write", upgraded_checkin_retry
            )
            if (
                upgraded_checkin_result[0] != 200
                or upgraded_checkin_result[1] != legacy_checkin_result[1]
            ):
                raise RuntimeError(
                    "upgraded exact retry did not replay the legacy check-in receipt: "
                    f"{upgraded_checkin_result!r} / {legacy_checkin_result!r}"
                )
            legacy_mode = day_mode_payload(
                OP_MODE_LEGACY_UPGRADED, CHECKIN_UPGRADED_DAY, "low"
            )
            legacy_mode_result = rpc(rest_port, token, "portal_checkin_mode_write", legacy_mode)
            if legacy_mode_result[0] != 200:
                raise RuntimeError(f"legacy day-mode fixture failed: {legacy_mode_result!r}")
            upgraded_mode_retry = dict(legacy_mode)
            upgraded_mode_retry["p_base_revision"] = None
            upgraded_mode_result = rpc(
                rest_port, token, "portal_checkin_mode_write", upgraded_mode_retry
            )
            if upgraded_mode_result[0] != 200 or upgraded_mode_result[1] != legacy_mode_result[1]:
                raise RuntimeError(
                    "upgraded exact retry did not replay the legacy day-mode receipt: "
                    f"{upgraded_mode_result!r} / {legacy_mode_result!r}"
                )

            direct_checkin_insert = rest_write(
                rest_port,
                token,
                "POST",
                "portal_checkins",
                {"day": CHECKIN_DIRECT_DAY, "mood": 2, "mira_reads": True},
            )
            if direct_checkin_insert[0] not in (200, 201):
                raise RuntimeError(
                    f"direct legacy check-in insert failed: {direct_checkin_insert!r}"
                )
            direct_content_state = psql_scalar(
                pg_port,
                "select (content_revision is not null)::int from public.portal_checkin_sync_states "
                f"where user_id = '{USER_ID}' and day = '{CHECKIN_DIRECT_DAY}'",
            )
            if direct_content_state != "1":
                raise RuntimeError(
                    "direct legacy check-in insert did not maintain content state: "
                    f"{direct_content_state}"
                )
            direct_mode_update = rest_write(
                rest_port,
                token,
                "PATCH",
                f"portal_checkins?day=eq.{CHECKIN_DIRECT_DAY}",
                {"day_mode": "low"},
            )
            if direct_mode_update[0] not in (200, 204):
                raise RuntimeError(f"direct legacy day-mode update failed: {direct_mode_update!r}")
            direct_mode_state = psql_scalar(
                pg_port,
                "select (mode_revision is not null)::int from public.portal_checkin_sync_states "
                f"where user_id = '{USER_ID}' and day = '{CHECKIN_DIRECT_DAY}'",
            )
            if direct_mode_state != "1":
                raise RuntimeError(
                    f"direct legacy day-mode update did not maintain mode state: {direct_mode_state}"
                )
            print(
                "wellness conditional check-in write evidence: "
                f"groups={checkin_group_state} absent={mode_only_state}"
            )

            legacy_journey_results = race_actions(
                lambda: rpc(
                    rest_port,
                    token,
                    "portal_journey_privacy_write",
                    journey_payload(OP_JOURNEY_LEGACY_OPEN, "patterns", True),
                ),
                lambda: rpc(
                    rest_port,
                    token,
                    "portal_journey_privacy_write",
                    journey_payload(OP_JOURNEY_LEGACY_CLOSE, "patterns", False),
                ),
            )
            if any(result[0] != 200 for result in legacy_journey_results):
                raise RuntimeError(
                    "legacy journey compatibility race did not preserve unconditional behavior: "
                    f"{legacy_journey_results!r}"
                )
            legacy_journey_receipts = psql_scalar(
                pg_port,
                "select count(*) from public.portal_member_sync_operations "
                f"where user_id = '{USER_ID}' and coll = 'portal_members' "
                "and row_id = 'journey:patterns'",
            )
            if legacy_journey_receipts != "2":
                raise RuntimeError(
                    "legacy journey last-writer-wins reproduction failed: "
                    f"receipts={legacy_journey_receipts}"
                )
            print(
                "wellness legacy journey last-writer-wins reproduction: "
                f"receipts={legacy_journey_receipts}"
            )

            legacy_journey = journey_payload(
                OP_JOURNEY_LEGACY_UPGRADED, "milestones", False
            )
            legacy_journey_result = rpc(
                rest_port, token, "portal_journey_privacy_write", legacy_journey
            )
            if legacy_journey_result[0] != 200:
                raise RuntimeError(f"legacy journey fixture failed: {legacy_journey_result!r}")
            upgraded_journey_retry = dict(legacy_journey)
            upgraded_journey_retry["p_base_revision"] = None
            upgraded_journey_result = rpc(
                rest_port, token, "portal_journey_privacy_write", upgraded_journey_retry
            )
            if (
                upgraded_journey_result[0] != 200
                or upgraded_journey_result[1] != legacy_journey_result[1]
            ):
                raise RuntimeError(
                    "upgraded exact retry did not replay the legacy journey receipt: "
                    f"{upgraded_journey_result!r} / {legacy_journey_result!r}"
                )

            journey_base = int(
                psql_scalar(
                    pg_port,
                    "select sync_revision from public.portal_journey_privacy_states "
                    f"where user_id = '{USER_ID}' and part = 'mood_chart'",
                )
            )
            journey_unknown = conditional_journey_payload(
                OP_JOURNEY_COND_UNKNOWN, "mood_chart", False, None
            )
            journey_unknown_result = rpc(
                rest_port, token, "portal_journey_privacy_write", journey_unknown
            )
            if not deleted_refusal(journey_unknown_result, "sync_conflict"):
                raise RuntimeError(
                    "unknown-base update of existing journey consent was not refused: "
                    f"{journey_unknown_result!r}"
                )
            journey_close = conditional_journey_payload(
                OP_JOURNEY_COND_CLOSE, "mood_chart", False, journey_base
            )
            journey_close_result = rpc(
                rest_port, token, "portal_journey_privacy_write", journey_close
            )
            if journey_close_result[0] != 200:
                raise RuntimeError(
                    f"conditional journey close failed: {journey_close_result!r}"
                )
            journey_close_revision = int(journey_close_result[1]["revision"])
            exact_journey_close = rpc(
                rest_port, token, "portal_journey_privacy_write", journey_close
            )
            if (
                exact_journey_close[0] != 200
                or exact_journey_close[1] != journey_close_result[1]
            ):
                raise RuntimeError(
                    "exact conditional journey replay failed: "
                    f"{exact_journey_close!r} / {journey_close_result!r}"
                )
            journey_altered_base = dict(journey_close)
            journey_altered_base["p_base_revision"] = journey_close_revision
            journey_altered_base_result = rpc(
                rest_port, token, "portal_journey_privacy_write", journey_altered_base
            )
            if not deleted_refusal(journey_altered_base_result, "key_conflict"):
                raise RuntimeError(
                    "base-only altered journey operation reuse was not refused: "
                    f"{journey_altered_base_result!r}"
                )

            journal_base = int(
                psql_scalar(
                    pg_port,
                    "select sync_revision from public.portal_journey_privacy_states "
                    f"where user_id = '{USER_ID}' and part = 'journal'",
                )
            )
            journal_close = conditional_journey_payload(
                OP_JOURNEY_COND_JOURNAL, "journal", False, journal_base
            )
            journal_close_result = rpc(
                rest_port, token, "portal_journey_privacy_write", journal_close
            )
            if journal_close_result[0] != 200:
                raise RuntimeError(
                    "correct-base independent journal consent write failed: "
                    f"{journal_close_result!r}"
                )
            journey_stale = conditional_journey_payload(
                OP_JOURNEY_COND_STALE, "mood_chart", True, journey_base
            )
            journey_stale_result = rpc(
                rest_port, token, "portal_journey_privacy_write", journey_stale
            )
            if not deleted_refusal(journey_stale_result, "sync_conflict"):
                raise RuntimeError(
                    f"stale journey consent write was not refused: {journey_stale_result!r}"
                )
            journey_reopen = conditional_journey_payload(
                OP_JOURNEY_COND_REOPEN, "mood_chart", True, journey_close_revision
            )
            journey_reopen_result = rpc(
                rest_port, token, "portal_journey_privacy_write", journey_reopen
            )
            if journey_reopen_result[0] != 200:
                raise RuntimeError(
                    f"correct-base journey reopen failed: {journey_reopen_result!r}"
                )
            journey_group_state = psql_scalar(
                pg_port,
                "select (select journey_mood_chart::int from public.portal_members "
                f"where user_id = '{USER_ID}') || '|' || "
                "(select journey_journal::int from public.portal_members "
                f"where user_id = '{USER_ID}') || '|' || "
                "(select count(*) from public.portal_member_sync_operations "
                f"where user_id = '{USER_ID}' and row_id = 'journey:mood_chart') || '|' || "
                "(select count(*) from public.portal_member_sync_operations "
                f"where user_id = '{USER_ID}' and row_id = 'journey:journal')",
            )
            if journey_group_state != "1|0|2|1":
                raise RuntimeError(
                    f"independent journey consent state failed: {journey_group_state}"
                )

            direct_journey_before = int(
                psql_scalar(
                    pg_port,
                    "select sync_revision from public.portal_journey_privacy_states "
                    f"where user_id = '{USER_ID}' and part = 'patterns'",
                )
            )
            direct_journey_value = psql_scalar(
                pg_port,
                f"select journey_patterns::int from public.portal_members where user_id = '{USER_ID}'",
            )
            direct_journey_update = rest_write(
                rest_port,
                token,
                "PATCH",
                f"portal_members?user_id=eq.{USER_ID}",
                {"journey_patterns": direct_journey_value != "1"},
            )
            if direct_journey_update[0] not in (200, 204):
                raise RuntimeError(
                    f"direct legacy journey update failed: {direct_journey_update!r}"
                )
            direct_journey_after = int(
                psql_scalar(
                    pg_port,
                    "select sync_revision from public.portal_journey_privacy_states "
                    f"where user_id = '{USER_ID}' and part = 'patterns'",
                )
            )
            if direct_journey_after <= direct_journey_before:
                raise RuntimeError(
                    "direct legacy journey update did not maintain consent state: "
                    f"{direct_journey_before}->{direct_journey_after}"
                )
            print(
                "wellness conditional journey write evidence: "
                f"state={journey_group_state} direct={direct_journey_before}->{direct_journey_after}"
            )

            direct_member_updates_before = int(
                psql_scalar(
                    pg_port,
                    "select coalesce(sum(write_count), 0) "
                    "from public.portal_member_sync_direct_write_counts "
                    f"where user_id = '{USER_ID}' and coll = 'portal_members' "
                    "and write_kind = 'update'",
                )
            )
            if direct_member_updates_before < 1:
                raise RuntimeError(
                    "legacy direct member-row writes were not measured before cutover enforcement"
                )
            cutover_legacy = journey_payload(
                OP_CUTOVER_LEGACY_RETRY, "milestones", True
            )
            cutover_legacy_result = rpc(
                rest_port, token, "portal_journey_privacy_write", cutover_legacy
            )
            if cutover_legacy_result[0] != 200:
                raise RuntimeError(
                    f"cutover legacy receipt fixture failed: {cutover_legacy_result!r}"
                )
            psql(
                pg_port,
                "-c",
                "update public.portal_settings set value = 'false'::jsonb "
                "where key = 'member_sync_legacy_writes_allowed'",
            )
            try:
                blocked_legacy = rpc(
                    rest_port,
                    token,
                    "portal_journey_privacy_write",
                    journey_payload(OP_CUTOVER_LEGACY_BLOCKED, "milestones", False),
                )
                if not deleted_refusal(blocked_legacy, "sync_upgrade_required"):
                    raise RuntimeError(
                        "first-use legacy RPC write was not refused by the cutover control: "
                        f"{blocked_legacy!r}"
                    )
                exact_cutover_retry = rpc(
                    rest_port, token, "portal_journey_privacy_write", cutover_legacy
                )
                if (
                    exact_cutover_retry[0] != 200
                    or exact_cutover_retry[1] != cutover_legacy_result[1]
                ):
                    raise RuntimeError(
                        "cutover control did not preserve exact legacy receipt reconciliation: "
                        f"{exact_cutover_retry!r} / {cutover_legacy_result!r}"
                    )
                milestones_base = int(
                    psql_scalar(
                        pg_port,
                        "select sync_revision from public.portal_journey_privacy_states "
                        f"where user_id = '{USER_ID}' and part = 'milestones'",
                    )
                )
                conditional_cutover = conditional_journey_payload(
                    OP_CUTOVER_CONDITIONAL, "milestones", False, milestones_base
                )
                conditional_cutover_result = rpc(
                    rest_port, token, "portal_journey_privacy_write", conditional_cutover
                )
                if conditional_cutover_result[0] != 200:
                    raise RuntimeError(
                        "conditional write did not remain admitted while the cutover control was enabled: "
                        f"{conditional_cutover_result!r}"
                    )
                direct_cutover = rest_write(
                    rest_port,
                    token,
                    "PATCH",
                    f"portal_members?user_id=eq.{USER_ID}",
                    {"journey_milestones": True},
                )
                if not deleted_refusal(direct_cutover, "sync_upgrade_required"):
                    raise RuntimeError(
                        "direct member-row write was not refused by the cutover control: "
                        f"{direct_cutover!r}"
                    )
                direct_member_updates_after = int(
                    psql_scalar(
                        pg_port,
                        "select coalesce(sum(write_count), 0) "
                        "from public.portal_member_sync_direct_write_counts "
                        f"where user_id = '{USER_ID}' and coll = 'portal_members' "
                        "and write_kind = 'update'",
                    )
                )
                if direct_member_updates_after != direct_member_updates_before:
                    raise RuntimeError(
                        "blocked or RPC member-row writes were miscounted as direct legacy writes: "
                        f"{direct_member_updates_before}->{direct_member_updates_after}"
                    )
            finally:
                psql(
                    pg_port,
                    "-c",
                    "update public.portal_settings set value = 'true'::jsonb "
                    "where key = 'member_sync_legacy_writes_allowed'",
                )

            contract_counts = psql_scalar(
                pg_port,
                "select count(*) filter (where admission_contract = 'legacy') || '|' || "
                "count(*) filter (where admission_contract = 'conditional') || '|' || "
                "count(*) filter (where admission_contract is null) "
                f"from public.portal_member_sync_operations where user_id = '{USER_ID}'",
            ).split("|")
            legacy_contract = psql_scalar(
                pg_port,
                "select admission_contract from public.portal_member_sync_operations "
                f"where user_id = '{USER_ID}' and operation_id = '{OP_CUTOVER_LEGACY_RETRY}'",
            )
            conditional_contract = psql_scalar(
                pg_port,
                "select admission_contract from public.portal_member_sync_operations "
                f"where user_id = '{USER_ID}' and operation_id = '{OP_CUTOVER_CONDITIONAL}'",
            )
            blocked_contract_receipts = psql_scalar(
                pg_port,
                "select count(*) from public.portal_member_sync_operations "
                f"where user_id = '{USER_ID}' and operation_id = '{OP_CUTOVER_LEGACY_BLOCKED}'",
            )
            if (
                len(contract_counts) != 3
                or int(contract_counts[0]) < 1
                or int(contract_counts[1]) < 1
                or int(contract_counts[2]) != 0
                or legacy_contract != "legacy"
                or conditional_contract != "conditional"
                or blocked_contract_receipts != "0"
            ):
                raise RuntimeError(
                    "legacy/conditional admission-contract measurement failed: "
                    f"counts={contract_counts!r} legacy={legacy_contract} "
                    f"conditional={conditional_contract} blocked={blocked_contract_receipts}"
                )
            print(
                "wellness legacy cutover control evidence: "
                f"contracts={contract_counts[0]}/{contract_counts[1]}/{contract_counts[2]} "
                f"blocked={blocked_contract_receipts} "
                f"direct={direct_member_updates_before}/{direct_member_updates_after}"
            )

            # Legacy clients can still write the table directly during cutover.
            # They do not take the RPC admission lock, so race a real PostgREST
            # merge-upsert against a real table DELETE. The table AFTER trigger
            # is the barrier for this existing-row conflict shape.
            psql(pg_port, "-c", f"""
insert into public.portal_journal_entries
  (id, user_id, body, created_at)
values ('{ROW_LEGACY}', '{USER_ID}', 'race-legacy-initial', '2026-01-01T00:00:00Z');
""")
            legacy_upsert_body = {
                "id": ROW_LEGACY,
                "user_id": USER_ID,
                "body": "race-legacy-update",
                "created_at": "2026-01-01T00:00:00Z",
                "local_day": None,
            }

            def legacy_delete():
                return rest_write(rest_port, token, "DELETE", f"portal_journal_entries?id=eq.{ROW_LEGACY}")

            def legacy_upsert():
                # Give DELETE the first admission attempt; the rows still
                # overlap because the test trigger holds that transaction open.
                time.sleep(0.05)
                return rest_write(
                    rest_port,
                    token,
                    "POST",
                    "portal_journal_entries",
                    legacy_upsert_body,
                    prefer="resolution=merge-duplicates",
                )

            legacy_delete_result, legacy_upsert_result = race_actions(legacy_delete, legacy_upsert)
            if (
                legacy_delete_result[0] not in (200, 204)
                or not (
                    legacy_upsert_result[0] in (200, 201)
                    or deleted_refusal(legacy_upsert_result, "journal_entry_deleted")
                )
            ):
                raise RuntimeError(
                    "legacy direct delete/upsert race returned an invalid outcome: "
                    f"{legacy_delete_result!r} / {legacy_upsert_result!r}"
                )
            legacy_state = psql_scalar(
                pg_port,
                "select (select count(*) from public.portal_journal_entries "
                f"where id = '{ROW_LEGACY}') || '|' || "
                "(select count(*) from public.portal_sync_tombstones "
                f"where user_id = '{USER_ID}' and coll = 'portal_journal_entries' and row_id = '{ROW_LEGACY}')",
            )
            if legacy_state != "0|1":
                raise RuntimeError(f"legacy direct delete/upsert atomicity failed: {legacy_state}")

            # A delete can target a row that has not reached the server yet.
            # Pause the tombstone write itself, then race that delete with the
            # row's first upsert. The per-row admission lock must make the
            # result match one serial order: either create-then-delete or
            # delete-then-refused-create. Without it the upsert can commit while
            # the tombstone is still uncommitted, leaving row plus tombstone.
            psql(pg_port, "-c", f"""
create or replace function public.test_tombstone_sync_pause()
returns trigger
language plpgsql
as $test$
begin
  if new.coll = 'portal_journal_entries' and new.row_id = '{ROW_NEW}' then
    perform pg_sleep(0.5);
  end if;
  return new;
end;
$test$;
drop trigger if exists test_tombstone_sync_pause on public.portal_sync_tombstones;
create trigger test_tombstone_sync_pause
  before insert on public.portal_sync_tombstones
  for each row execute function public.test_tombstone_sync_pause();
""")
            new_delete = write_payload(
                OP_NEW_DELETE, ROW_NEW, "race-never-present",
                "2026-01-01T00:00:00Z", None, deleted=True,
            )
            new_create = write_payload(
                OP_NEW_CREATE, ROW_NEW, "race-never-present-created",
                "2026-01-01T00:00:00Z", None,
            )
            new_delete_result, new_create_result = race_two(
                rest_port, token, "portal_journal_sync_write", new_delete, new_create,
            )
            if new_delete_result[0] != 200 or not (new_create_result[0] == 200 or deleted_refusal(new_create_result, "journal_entry_deleted")):
                raise RuntimeError(
                    "never-present delete/create PostgREST race returned an invalid outcome: "
                    f"{new_delete_result!r} / {new_create_result!r}"
                )
            new_state = psql_scalar(
                pg_port,
                "select (select count(*) from public.portal_journal_entries "
                f"where id = '{ROW_NEW}') || '|' || "
                "(select count(*) from public.portal_sync_tombstones "
                f"where user_id = '{USER_ID}' and coll = 'portal_journal_entries' and row_id = '{ROW_NEW}') || '|' || "
                "(select count(*) from public.portal_member_sync_operations "
                f"where user_id = '{USER_ID}' and operation_id = '{OP_NEW_DELETE}') || '|' || "
                "(select coalesce(max((result->>'revision')::bigint), 0) from public.portal_member_sync_operations "
                f"where user_id = '{USER_ID}' and operation_id = '{OP_NEW_DELETE}') || '|' || "
                "(select coalesce(max((result->>'revision')::bigint), 0) from public.portal_member_sync_operations "
                f"where user_id = '{USER_ID}' and operation_id = '{OP_NEW_CREATE}')",
            )
            parts = new_state.split("|")
            if (
                len(parts) != 5
                or parts[0] != "0"
                or parts[1] != "1"
                or parts[2] != "1"
                or int(parts[3]) <= int(parts[4])
            ):
                raise RuntimeError(f"never-present delete/create PostgREST ordering failed: {new_state}")

            gateway = core_gateway(rest_port)
            try:
                gateway_port = gateway.server_address[1]
                with tempfile.TemporaryDirectory(prefix="wellness-core-probe-") as core_dir:
                    db_path = Path(core_dir) / "wellness.db"
                    CoreGateway.drop_first_journal_sync = True
                    CoreGateway.dropped_journal_sync = 0
                    written = run_core_example(db_path, "write", gateway_port)
                    if CoreGateway.dropped_journal_sync != 1:
                        raise RuntimeError(
                            "the committed first journal response was not dropped exactly once: "
                            f"{CoreGateway.dropped_journal_sync}"
                        )
                    entry_id = written.get("entry_id")
                    if not entry_id or written.get("synced_body") != "real public core journal round trip":
                        raise RuntimeError(f"Wellness core write probe result failed: {written!r}")
                    write_state = psql_scalar(
                        pg_port,
                        "select (select count(*) from public.portal_journal_entries "
                        f"where id = '{entry_id}' and user_id = '{CORE_USER_ID}' "
                        "and body = 'real public core journal round trip' and local_day is not null) || '|' || "
                        "(select count(*) from public.portal_sync_tombstones "
                        f"where user_id = '{CORE_USER_ID}' and row_id = '{entry_id}') || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and row_id = '{entry_id}')",
                    )
                    if write_state != "1|0|1":
                        raise RuntimeError(f"Wellness core exact-retry write state failed: {write_state}")
                    print(
                        "wellness core write probe: "
                        f"{json.dumps(written, sort_keys=True)} state={write_state}"
                    )

                    deleted = run_core_example(db_path, "delete", gateway_port, entry_id)
                    if deleted.get("deleted_entry_id") != entry_id:
                        raise RuntimeError(f"Wellness core delete probe result failed: {deleted!r}")
                    delete_state = psql_scalar(
                        pg_port,
                        "select (select count(*) from public.portal_journal_entries "
                        f"where id = '{entry_id}') || '|' || "
                        "(select count(*) from public.portal_sync_tombstones "
                        f"where user_id = '{CORE_USER_ID}' and coll = 'portal_journal_entries' and row_id = '{entry_id}') || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and row_id = '{entry_id}') || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and row_id = '{entry_id}' and result->>'deleted' = 'false') || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and row_id = '{entry_id}' and result->>'deleted' = 'true')",
                    )
                    if delete_state != "0|1|2|1|1":
                        raise RuntimeError(f"Wellness core delete tombstone state failed: {delete_state}")
                    print(
                        "wellness core delete probe: "
                        f"{json.dumps(deleted, sort_keys=True)} state={delete_state}"
                    )

                    alpha_db = Path(core_dir) / "alpha-device.db"
                    beta_db = Path(core_dir) / "beta-device.db"
                    alpha_body = "alpha device journal"
                    beta_body = "beta device journal"
                    beta_second_body = "beta offline journal"
                    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
                        alpha_future = pool.submit(
                            run_core_example, alpha_db, "stage", gateway_port, alpha_body
                        )
                        beta_future = pool.submit(
                            run_core_example, beta_db, "stage", gateway_port, beta_body
                        )
                        alpha_staged = alpha_future.result()
                        beta_staged = beta_future.result()
                    alpha_id = alpha_staged.get("entry_id")
                    beta_id = beta_staged.get("entry_id")
                    if (
                        alpha_staged.get("staged_body") != alpha_body
                        or beta_staged.get("staged_body") != beta_body
                        or not alpha_id
                        or not beta_id
                        or alpha_id == beta_id
                    ):
                        raise RuntimeError(
                            f"multi-device staging failed: {alpha_staged!r} {beta_staged!r}"
                        )

                    # Both devices first push concurrently. Depending on the
                    # overlap, either first pull may happen before the other
                    # device's commit; the second pull is the convergence point.
                    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
                        first_alpha = pool.submit(pull_core_entries, alpha_db, gateway_port)
                        first_beta = pool.submit(pull_core_entries, beta_db, gateway_port)
                        first_alpha.result()
                        first_beta.result()
                    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
                        alpha_converged_future = pool.submit(
                            pull_core_entries, alpha_db, gateway_port
                        )
                        beta_converged_future = pool.submit(
                            pull_core_entries, beta_db, gateway_port
                        )
                        alpha_converged = alpha_converged_future.result()
                        beta_converged = beta_converged_future.result()
                    converged_ids = {alpha_id, beta_id}
                    require_exact_core_entries(alpha_converged, converged_ids, "alpha convergence")
                    require_exact_core_entries(beta_converged, converged_ids, "beta convergence")
                    if (
                        alpha_converged[alpha_id].get("body") != alpha_body
                        or alpha_converged[beta_id].get("body") != beta_body
                        or beta_converged[alpha_id].get("body") != alpha_body
                        or beta_converged[beta_id].get("body") != beta_body
                    ):
                        raise RuntimeError(
                            "multi-device converged journal bodies diverged: "
                            f"{alpha_converged!r} {beta_converged!r}"
                        )

                    beta_second = run_core_example(
                        beta_db, "stage", gateway_port, beta_second_body
                    )
                    beta_second_id = beta_second.get("entry_id")
                    if (
                        beta_second.get("staged_body") != beta_second_body
                        or not beta_second_id
                        or beta_second_id in converged_ids
                    ):
                        raise RuntimeError(f"offline beta staging failed: {beta_second!r}")
                    run_core_example(alpha_db, "delete", gateway_port, alpha_id)

                    beta_after_delete = pull_core_entries(beta_db, gateway_port)
                    alpha_after_delete = pull_core_entries(alpha_db, gateway_port)
                    surviving_ids = {beta_id, beta_second_id}
                    require_exact_core_entries(
                        beta_after_delete, surviving_ids, "beta post-delete convergence"
                    )
                    require_exact_core_entries(
                        alpha_after_delete, surviving_ids, "alpha post-delete convergence"
                    )
                    if (
                        beta_after_delete[beta_id].get("body") != beta_body
                        or beta_after_delete[beta_second_id].get("body") != beta_second_body
                        or alpha_after_delete[beta_id].get("body") != beta_body
                        or alpha_after_delete[beta_second_id].get("body") != beta_second_body
                    ):
                        raise RuntimeError(
                            "post-delete multi-device journal bodies diverged: "
                            f"{beta_after_delete!r} {alpha_after_delete!r}"
                        )

                    multi_state = psql_scalar(
                        pg_port,
                        "select (select count(*) from public.portal_journal_entries "
                        f"where user_id = '{CORE_USER_ID}' and id = '{alpha_id}') || '|' || "
                        "(select count(*) from public.portal_sync_tombstones "
                        f"where user_id = '{CORE_USER_ID}' and coll = 'portal_journal_entries' and row_id = '{alpha_id}') || '|' || "
                        "(select count(*) from public.portal_journal_entries "
                        f"where user_id = '{CORE_USER_ID}' and id in ('{beta_id}', '{beta_second_id}')) || '|' || "
                        "(select count(*) from public.portal_journal_entries "
                        f"where user_id = '{CORE_USER_ID}' and id in ('{beta_id}', '{beta_second_id}') and local_day is not null) || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and row_id in ('{alpha_id}', '{beta_id}', '{beta_second_id}')) || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and row_id in ('{alpha_id}', '{beta_id}', '{beta_second_id}') and result->>'deleted' = 'false') || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and row_id in ('{alpha_id}', '{beta_id}', '{beta_second_id}') and result->>'deleted' = 'true')",
                    )
                    if multi_state != "0|1|2|2|4|3|1":
                        raise RuntimeError(
                            f"multi-device server row/tombstone/receipt state failed: {multi_state}"
                        )
                    print(
                        "wellness core multi-device probe: "
                        + json.dumps(
                            {
                                "alpha_deleted": alpha_id,
                                "beta_survived": beta_id,
                                "beta_offline_survived": beta_second_id,
                            },
                            sort_keys=True,
                        )
                        + f" state={multi_state}"
                    )

                    gamma_db = Path(core_dir) / "gamma-device.db"
                    delta_db = Path(core_dir) / "delta-device.db"
                    shared_base_body = "shared base journal"
                    gamma_edit_body = "gamma offline edit"
                    delta_edit_body = "delta offline edit"
                    shared = run_core_example(
                        gamma_db, "stage", gateway_port, shared_base_body
                    )
                    shared_id = shared.get("entry_id")
                    if not shared_id:
                        raise RuntimeError(f"shared-row staging failed: {shared!r}")
                    gamma_created = pull_core_entries(gamma_db, gateway_port)
                    require_core_row(
                        gamma_created, shared_id, shared_base_body, "shared-row create convergence"
                    )
                    delta_created = pull_core_entries(delta_db, gateway_port)
                    require_core_row(
                        delta_created, shared_id, shared_base_body, "shared-row second-device read"
                    )

                    gamma_edit = run_core_example(
                        gamma_db, "stage-edit", gateway_port, shared_id, gamma_edit_body
                    )
                    delta_edit = run_core_example(
                        delta_db, "stage-edit", gateway_port, shared_id, delta_edit_body
                    )
                    if (
                        gamma_edit.get("staged_body") != gamma_edit_body
                        or delta_edit.get("staged_body") != delta_edit_body
                    ):
                        raise RuntimeError(
                            f"same-row offline edit staging failed: {gamma_edit!r} {delta_edit!r}"
                        )
                    gamma_after_edit = pull_core_entries(gamma_db, gateway_port)
                    delta_after_edit = pull_core_entries(delta_db, gateway_port)
                    gamma_final = pull_core_entries(gamma_db, gateway_port)
                    if (
                        gamma_after_edit.get(shared_id, {}).get("body") != gamma_edit_body
                        or gamma_final.get(shared_id, {}).get("body") != gamma_edit_body
                    ):
                        raise RuntimeError(
                            "the first admitted same-row edit did not remain authoritative: "
                            f"{gamma_after_edit!r} {gamma_final!r}"
                        )
                    delta_conflict_row = delta_after_edit.get(shared_id, {})
                    if (
                        delta_conflict_row.get("body") != delta_edit_body
                        or not delta_conflict_row.get("pending_sync")
                        or delta_conflict_row.get("sync_error") != "sync_conflict"
                    ):
                        raise RuntimeError(
                            "the conflicting offline edit was not preserved pending on its device: "
                            f"{delta_after_edit!r}"
                        )
                    conflict_state = psql_scalar(
                        pg_port,
                        "select (select count(*) from public.portal_journal_entries "
                        f"where user_id = '{CORE_USER_ID}' and id = '{shared_id}' "
                        f"and body = '{gamma_edit_body}') || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and row_id = '{shared_id}')",
                    )
                    if conflict_state != "1|2":
                        raise RuntimeError(
                            "same-row stale offline edit was not rejected as a conflict: "
                            f"{conflict_state}"
                        )
                    print(
                        "wellness core same-row conflict probe: "
                        + json.dumps(
                            {
                                "entry_id": shared_id,
                                "authoritative_body": gamma_edit_body,
                                "conflicting_body_preserved": delta_edit_body,
                                "conflict_error_exposed": delta_conflict_row.get("sync_error"),
                            },
                            sort_keys=True,
                        )
                        + f" state={conflict_state}"
                    )

                    # The post-refusal pull carries the authoritative row beside
                    # the visible local copy. Accepting that copy is local-only
                    # reconciliation: no network mutation is needed or allowed.
                    pull_core_entries(delta_db, gateway_port)
                    use_server = run_core_example(
                        delta_db, "journal-use-server", gateway_port, shared_id
                    )
                    if (
                        use_server.get("resolved_entry_id") != shared_id
                        or use_server.get("body") != gamma_edit_body
                        or use_server.get("pending_sync")
                        or use_server.get("sync_error") is not None
                    ):
                        raise RuntimeError(
                            "accepting the authoritative journal copy did not reconcile the row: "
                            f"{use_server!r}"
                        )
                    delta_after_use = pull_core_entries(delta_db, gateway_port)
                    require_core_row(
                        delta_after_use,
                        shared_id,
                        gamma_edit_body,
                        "journal use-server reconciliation",
                    )

                    # Rebuild the same conflict shape from a clean base, then
                    # deliberately keep this device's newer words. The core must
                    # rebase them on the authoritative revision and mint a new
                    # operation rather than retrying the refused one.
                    gamma_resolution_body = "gamma resolution edit"
                    delta_resolution_body = "delta resolution edit"
                    gamma_resolution_stage = run_core_example(
                        gamma_db,
                        "stage-edit",
                        gateway_port,
                        shared_id,
                        gamma_resolution_body,
                    )
                    delta_resolution_stage = run_core_example(
                        delta_db,
                        "stage-edit",
                        gateway_port,
                        shared_id,
                        delta_resolution_body,
                    )
                    if (
                        gamma_resolution_stage.get("staged_body") != gamma_resolution_body
                        or delta_resolution_stage.get("staged_body") != delta_resolution_body
                    ):
                        raise RuntimeError(
                            "resolution conflict staging failed: "
                            f"{gamma_resolution_stage!r} {delta_resolution_stage!r}"
                        )
                    gamma_resolution = pull_core_entries(gamma_db, gateway_port)
                    require_core_row(
                        gamma_resolution,
                        shared_id,
                        gamma_resolution_body,
                        "gamma resolution write",
                    )
                    delta_resolution_conflict = pull_core_entries(delta_db, gateway_port)
                    delta_resolution_row = delta_resolution_conflict.get(shared_id, {})
                    if (
                        delta_resolution_row.get("body") != delta_resolution_body
                        or not delta_resolution_row.get("pending_sync")
                        or delta_resolution_row.get("sync_error") != "sync_conflict"
                    ):
                        raise RuntimeError(
                            "the second conflicting journal edit was not preserved pending: "
                            f"{delta_resolution_conflict!r}"
                        )
                    keep_local = run_core_example(
                        delta_db, "journal-keep-local", gateway_port, shared_id
                    )
                    if (
                        keep_local.get("resolved_entry_id") != shared_id
                        or keep_local.get("body") != delta_resolution_body
                        or not keep_local.get("pending_sync")
                        or keep_local.get("sync_error") is not None
                    ):
                        raise RuntimeError(
                            "keeping the local journal copy did not rebase it pending: "
                            f"{keep_local!r}"
                        )
                    delta_after_keep = pull_core_entries(delta_db, gateway_port)
                    require_core_row(
                        delta_after_keep,
                        shared_id,
                        delta_resolution_body,
                        "journal keep-local reconciliation",
                    )
                    gamma_after_keep = pull_core_entries(gamma_db, gateway_port)
                    require_core_row(
                        gamma_after_keep,
                        shared_id,
                        delta_resolution_body,
                        "journal keep-local convergence",
                    )
                    resolution_state = psql_scalar(
                        pg_port,
                        "select (select count(*) from public.portal_journal_entries "
                        f"where user_id = '{CORE_USER_ID}' and id = '{shared_id}' "
                        f"and body = '{delta_resolution_body}') || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and row_id = '{shared_id}')",
                    )
                    if resolution_state != "1|4":
                        raise RuntimeError(
                            "journal conflict-resolution receipt state failed: "
                            f"{resolution_state}"
                        )
                    print(
                        "wellness core journal conflict-resolution probe: "
                        + json.dumps(
                            {
                                "entry_id": shared_id,
                                "use_server_body": gamma_edit_body,
                                "keep_local_body": delta_resolution_body,
                                "final_body": delta_resolution_body,
                            },
                            sort_keys=True,
                        )
                        + f" state={resolution_state}"
                    )

                    record_base_title = "shared base record"
                    record_created = run_core_example(
                        gamma_db, "record-add", gateway_port, record_base_title
                    )
                    record_id = record_created.get("record_item_id")
                    if not record_id or record_created.get("pending_after_sync"):
                        raise RuntimeError(f"shared record create failed: {record_created!r}")
                    delta_record_created = pull_core_records(delta_db, gateway_port)
                    delta_record = delta_record_created.get(record_id)
                    if (
                        delta_record is None
                        or delta_record.get("mira_shared")
                        or delta_record.get("pending_sync")
                    ):
                        raise RuntimeError(
                            "shared record did not converge to the second device: "
                            f"{delta_record_created!r}"
                        )

                    gamma_share = run_core_example(
                        gamma_db, "record-share", gateway_port, record_id
                    )
                    delta_delete = run_core_example(
                        delta_db, "record-delete", gateway_port, record_id
                    )
                    if (
                        gamma_share.get("shared_record_item_id") != record_id
                        or delta_delete.get("deleted_record_item_id") != record_id
                    ):
                        raise RuntimeError(
                            "same-row record mutation staging failed: "
                            f"{gamma_share!r} {delta_delete!r}"
                        )
                    gamma_after_share = pull_core_records(gamma_db, gateway_port)
                    delta_after_delete = pull_core_records(delta_db, gateway_port)
                    gamma_record_final = pull_core_records(gamma_db, gateway_port)
                    gamma_shared = gamma_after_share.get(record_id, {})
                    gamma_final_row = gamma_record_final.get(record_id, {})
                    if (
                        gamma_shared.get("mira_shared") is not True
                        or gamma_shared.get("pending_sync")
                        or gamma_final_row.get("mira_shared") is not True
                        or gamma_final_row.get("pending_sync")
                    ):
                        raise RuntimeError(
                            "the first admitted same-row record share did not remain authoritative: "
                            f"{gamma_after_share!r} {gamma_record_final!r}"
                        )
                    record_conflict_state = psql_scalar(
                        pg_port,
                        "select (select count(*) from public.portal_health_items "
                        f"where user_id = '{CORE_USER_ID}' and id = '{record_id}' "
                        "and mira_shared) || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and coll = 'portal_health_items' "
                        f"and row_id = '{record_id}') || '|' || "
                        "(select count(*) from public.portal_sync_tombstones "
                        f"where user_id = '{CORE_USER_ID}' and coll = 'portal_health_items' "
                        f"and row_id = '{record_id}')",
                    )
                    if record_conflict_state != "1|2|0":
                        raise RuntimeError(
                            "same-row stale record delete was not rejected as a conflict: "
                            f"{record_conflict_state}; delta rows {delta_after_delete!r}"
                        )
                    print(
                        "wellness core same-row record conflict probe: "
                        + json.dumps(
                            {
                                "item_id": record_id,
                                "authoritative_shared": True,
                                "stale_delete_rejected": True,
                            },
                            sort_keys=True,
                        )
                        + f" state={record_conflict_state}"
                    )

                    # The post-refusal record pull carries the authoritative row
                    # beside the hidden local delete. Accepting that copy is
                    # device-local reconciliation: the row becomes visible again
                    # without another network mutation.
                    use_server_record = run_core_example(
                        delta_db, "record-use-server", gateway_port, record_id
                    )
                    if (
                        use_server_record.get("resolved_record_id") != record_id
                        or use_server_record.get("visible") is not True
                        or use_server_record.get("mira_shared") is not True
                        or use_server_record.get("pending_sync") is not False
                    ):
                        raise RuntimeError(
                            "accepting the authoritative record copy did not reconcile the row: "
                            f"{use_server_record!r}"
                        )
                    delta_record_after_use = pull_core_records(delta_db, gateway_port)
                    used_record = delta_record_after_use.get(record_id, {})
                    if (
                        used_record.get("mira_shared") is not True
                        or used_record.get("pending_sync")
                    ):
                        raise RuntimeError(
                            "record use-server reconciliation did not survive resync: "
                            f"{delta_record_after_use!r}"
                        )
                    record_use_state = psql_scalar(
                        pg_port,
                        "select (select count(*) from public.portal_health_items "
                        f"where user_id = '{CORE_USER_ID}' and id = '{record_id}' "
                        "and mira_shared) || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and coll = 'portal_health_items' "
                        f"and row_id = '{record_id}') || '|' || "
                        "(select count(*) from public.portal_sync_tombstones "
                        f"where user_id = '{CORE_USER_ID}' and coll = 'portal_health_items' "
                        f"and row_id = '{record_id}')",
                    )
                    if record_use_state != "1|2|0":
                        raise RuntimeError(
                            "record use-server mutated the authoritative row or receipts: "
                            f"{record_use_state}"
                        )

                    # Rebuild the same shape on a fresh row, then deliberately
                    # keep this device's deletion. The core must rebase it on the
                    # authoritative revision and mint a new operation; the next
                    # sync admits exactly one delete and converges both devices.
                    record_keep_title = "shared keep-local record"
                    record_keep_created = run_core_example(
                        gamma_db, "record-add", gateway_port, record_keep_title
                    )
                    record_keep_id = record_keep_created.get("record_item_id")
                    if not record_keep_id or record_keep_created.get("pending_after_sync"):
                        raise RuntimeError(
                            f"keep-local record create failed: {record_keep_created!r}"
                        )
                    pull_core_records(delta_db, gateway_port)
                    run_core_example(gamma_db, "record-share", gateway_port, record_keep_id)
                    run_core_example(delta_db, "record-delete", gateway_port, record_keep_id)
                    pull_core_records(gamma_db, gateway_port)
                    delta_keep_conflict = pull_core_records(delta_db, gateway_port)
                    if record_keep_id in delta_keep_conflict:
                        raise RuntimeError(
                            "conflicted local record delete became visible before resolution: "
                            f"{delta_keep_conflict!r}"
                        )
                    keep_local_record = run_core_example(
                        delta_db, "record-keep-local", gateway_port, record_keep_id
                    )
                    if (
                        keep_local_record.get("resolved_record_id") != record_keep_id
                        or keep_local_record.get("visible") is not False
                    ):
                        raise RuntimeError(
                            "keeping the local record delete did not preserve the hidden row: "
                            f"{keep_local_record!r}"
                        )
                    delta_records_after_keep = pull_core_records(delta_db, gateway_port)
                    gamma_records_after_keep = pull_core_records(gamma_db, gateway_port)
                    if (
                        record_keep_id in delta_records_after_keep
                        or record_keep_id in gamma_records_after_keep
                    ):
                        raise RuntimeError(
                            "kept local record delete did not converge as absent: "
                            f"{delta_records_after_keep!r} {gamma_records_after_keep!r}"
                        )
                    record_keep_state = psql_scalar(
                        pg_port,
                        "select (select count(*) from public.portal_health_items "
                        f"where user_id = '{CORE_USER_ID}' and id = '{record_keep_id}') || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and coll = 'portal_health_items' "
                        f"and row_id = '{record_keep_id}') || '|' || "
                        "(select count(*) from public.portal_sync_tombstones "
                        f"where user_id = '{CORE_USER_ID}' and coll = 'portal_health_items' "
                        f"and row_id = '{record_keep_id}')",
                    )
                    if record_keep_state != "0|3|1":
                        raise RuntimeError(
                            "record keep-local row/receipt/tombstone state failed: "
                            f"{record_keep_state}"
                        )
                    print(
                        "wellness core record conflict-resolution probe: "
                        + json.dumps(
                            {
                                "use_server_item_id": record_id,
                                "keep_local_item_id": record_keep_id,
                                "use_server_shared": True,
                                "keep_local_deleted": True,
                            },
                            sort_keys=True,
                        )
                        + f" use={record_use_state} keep={record_keep_state}"
                    )

                    # A visible record mutation exposes the exact conflict state
                    # through the public core row. The server code itself remains
                    # transport evidence only; the UI proves its member-facing
                    # wording in the widget tests.
                    visible_record_title = "visible conflict record"
                    visible_created = run_core_example(
                        gamma_db, "record-add", gateway_port, visible_record_title
                    )
                    visible_record_id = visible_created.get("record_item_id")
                    if not visible_record_id or visible_created.get("pending_after_sync"):
                        raise RuntimeError(
                            f"visible-conflict record create failed: {visible_created!r}"
                        )
                    pull_core_records(delta_db, gateway_port)
                    run_core_example(gamma_db, "record-share", gateway_port, visible_record_id)
                    run_core_example(delta_db, "record-unshare", gateway_port, visible_record_id)
                    pull_core_records(gamma_db, gateway_port)
                    visible_conflict_rows = pull_core_records(delta_db, gateway_port)
                    visible_conflict = visible_conflict_rows.get(visible_record_id, {})
                    if (
                        visible_conflict.get("mira_shared") is not False
                        or visible_conflict.get("pending_sync") is not True
                        or visible_conflict.get("sync_error") != "sync_conflict"
                    ):
                        raise RuntimeError(
                            "record visibility conflict was not exposed exactly: "
                            f"{visible_conflict_rows!r}"
                        )
                    visible_conflict_state = psql_scalar(
                        pg_port,
                        "select (select count(*) from public.portal_health_items "
                        f"where user_id = '{CORE_USER_ID}' and id = '{visible_record_id}' "
                        "and mira_shared) || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and coll = 'portal_health_items' "
                        f"and row_id = '{visible_record_id}')",
                    )
                    if visible_conflict_state != "1|2":
                        raise RuntimeError(
                            "visible record conflict state failed: "
                            f"{visible_conflict_state}"
                        )
                    print(
                        "wellness core record conflict-visibility probe: "
                        + json.dumps(
                            {
                                "item_id": visible_record_id,
                                "local_shared": False,
                                "sync_error": visible_conflict.get("sync_error"),
                            },
                            sort_keys=True,
                        )
                        + f" state={visible_conflict_state}"
                    )

                    guide_base_body = "shared base guide line"
                    guide_created = run_core_example(
                        gamma_db, "guide-add", gateway_port, guide_base_body
                    )
                    guide_id = guide_created.get("guide_line_id")
                    if not guide_id or guide_created.get("pending_after_sync"):
                        raise RuntimeError(f"shared guide line create failed: {guide_created!r}")
                    delta_guide_created, _ = pull_core_guide(delta_db, gateway_port)
                    delta_guide = delta_guide_created.get(guide_id)
                    if (
                        delta_guide is None
                        or delta_guide.get("body") != guide_base_body
                        or delta_guide.get("pending_sync")
                    ):
                        raise RuntimeError(
                            "shared guide line did not converge to the second device: "
                            f"{delta_guide_created!r}"
                        )

                    gamma_guide_body = "gamma offline guide edit"
                    gamma_guide_edit = run_core_example(
                        gamma_db, "guide-edit", gateway_port, guide_id, gamma_guide_body
                    )
                    delta_guide_remove = run_core_example(
                        delta_db, "guide-remove", gateway_port, guide_id
                    )
                    if (
                        gamma_guide_edit.get("edited_guide_line_id") != guide_id
                        or delta_guide_remove.get("removed_guide_line_id") != guide_id
                    ):
                        raise RuntimeError(
                            "same-row guide mutation staging failed: "
                            f"{gamma_guide_edit!r} {delta_guide_remove!r}"
                        )
                    gamma_after_guide_edit, _ = pull_core_guide(gamma_db, gateway_port)
                    delta_after_guide_remove, _ = pull_core_guide(delta_db, gateway_port)
                    gamma_guide_final, _ = pull_core_guide(gamma_db, gateway_port)
                    gamma_guide = gamma_after_guide_edit.get(guide_id, {})
                    gamma_final_guide = gamma_guide_final.get(guide_id, {})
                    if (
                        gamma_guide.get("body") != gamma_guide_body
                        or gamma_guide.get("pending_sync")
                        or gamma_final_guide.get("body") != gamma_guide_body
                        or gamma_final_guide.get("pending_sync")
                    ):
                        raise RuntimeError(
                            "the first admitted same-row guide edit did not remain authoritative: "
                            f"{gamma_after_guide_edit!r} {gamma_guide_final!r}"
                        )
                    guide_conflict_state = psql_scalar(
                        pg_port,
                        "select (select count(*) from public.portal_guide_lines "
                        f"where user_id = '{CORE_USER_ID}' and id = '{guide_id}' "
                        f"and body = '{gamma_guide_body}' and archived_at is null) || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and coll = 'portal_guide_lines' "
                        f"and row_id = '{guide_id}')",
                    )
                    if guide_conflict_state != "1|2":
                        raise RuntimeError(
                            "same-row stale guide removal was not rejected as a conflict: "
                            f"{guide_conflict_state}; delta rows {delta_after_guide_remove!r}"
                        )
                    print(
                        "wellness core same-row guide conflict probe: "
                        + json.dumps(
                            {
                                "line_id": guide_id,
                                "authoritative_body": gamma_guide_body,
                                "stale_remove_rejected": True,
                            },
                            sort_keys=True,
                        )
                        + f" state={guide_conflict_state}"
                    )

                    # A visible guide-line edit exposes the exact conflict state
                    # through the public core row. The raw server code remains
                    # transport evidence only; the widget tests prove the words.
                    visible_guide_base = "visible base guide line"
                    visible_created = run_core_example(
                        gamma_db, "guide-add", gateway_port, visible_guide_base
                    )
                    visible_guide_id = visible_created.get("guide_line_id")
                    if not visible_guide_id or visible_created.get("pending_after_sync"):
                        raise RuntimeError(
                            f"visible-conflict guide create failed: {visible_created!r}"
                        )
                    pull_core_guide(delta_db, gateway_port)
                    visible_gamma_body = "gamma admitted visible guide edit"
                    visible_delta_body = "delta refused visible guide edit"
                    run_core_example(
                        gamma_db, "guide-edit", gateway_port, visible_guide_id, visible_gamma_body
                    )
                    run_core_example(
                        delta_db, "guide-edit", gateway_port, visible_guide_id, visible_delta_body
                    )
                    pull_core_guide(gamma_db, gateway_port)
                    visible_guide_rows, _ = pull_core_guide(delta_db, gateway_port)
                    visible_guide = visible_guide_rows.get(visible_guide_id, {})
                    if (
                        visible_guide.get("body") != visible_delta_body
                        or visible_guide.get("pending_sync") is not True
                        or visible_guide.get("sync_error") != "sync_conflict"
                    ):
                        raise RuntimeError(
                            "guide visibility conflict was not exposed exactly: "
                            f"{visible_guide_rows!r}"
                        )
                    visible_guide_state = psql_scalar(
                        pg_port,
                        "select (select count(*) from public.portal_guide_lines "
                        f"where user_id = '{CORE_USER_ID}' and id = '{visible_guide_id}' "
                        f"and body = '{visible_gamma_body}' and archived_at is null) || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and coll = 'portal_guide_lines' "
                        f"and row_id = '{visible_guide_id}')",
                    )
                    if visible_guide_state != "1|2":
                        raise RuntimeError(
                            "visible guide conflict state failed: "
                            f"{visible_guide_state}"
                        )
                    print(
                        "wellness core guide conflict-visibility probe: "
                        + json.dumps(
                            {
                                "line_id": visible_guide_id,
                                "local_body": visible_delta_body,
                                "sync_error": visible_guide.get("sync_error"),
                            },
                            sort_keys=True,
                        )
                        + f" state={visible_guide_state}"
                    )

                    # Guide conflict resolution is explicit reconciliation: using
                    # the server never mutates the network; keeping local mints a
                    # new operation on top of the authoritative revision.
                    use_server_result = run_core_example(
                        delta_db, "guide-use-server", gateway_port, visible_guide_id
                    )
                    if (
                        use_server_result.get("visible") is not True
                        or use_server_result.get("body") != visible_gamma_body
                        or use_server_result.get("pending_sync") is not False
                        or use_server_result.get("sync_error") is not None
                    ):
                        raise RuntimeError(
                            "guide use-server reconciliation failed: "
                            f"{use_server_result!r}"
                        )
                    use_server_state = psql_scalar(
                        pg_port,
                        "select (select count(*) from public.portal_guide_lines "
                        f"where user_id = '{CORE_USER_ID}' and id = '{visible_guide_id}' "
                        f"and body = '{visible_gamma_body}' and archived_at is null) || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and coll = 'portal_guide_lines' "
                        f"and row_id = '{visible_guide_id}')",
                    )
                    if use_server_state != "1|2":
                        raise RuntimeError(
                            "guide use-server mutated or lost authoritative state: "
                            f"{use_server_state}"
                        )

                    keep_guide_base = "resolution base guide line"
                    keep_created = run_core_example(
                        gamma_db, "guide-add", gateway_port, keep_guide_base
                    )
                    keep_guide_id = keep_created.get("guide_line_id")
                    if not keep_guide_id or keep_created.get("pending_after_sync"):
                        raise RuntimeError(
                            f"resolution guide create failed: {keep_created!r}"
                        )
                    pull_core_guide(delta_db, gateway_port)
                    keep_gamma_body = "gamma admitted resolution guide edit"
                    keep_delta_body = "delta kept resolution guide edit"
                    run_core_example(
                        gamma_db, "guide-edit", gateway_port, keep_guide_id, keep_gamma_body
                    )
                    run_core_example(
                        delta_db, "guide-edit", gateway_port, keep_guide_id, keep_delta_body
                    )
                    pull_core_guide(gamma_db, gateway_port)
                    pull_core_guide(delta_db, gateway_port)
                    keep_resolution = run_core_example(
                        delta_db, "guide-keep-local", gateway_port, keep_guide_id
                    )
                    if (
                        keep_resolution.get("visible") is not True
                        or keep_resolution.get("body") != keep_delta_body
                        or keep_resolution.get("pending_sync") is not True
                        or keep_resolution.get("sync_error") is not None
                    ):
                        raise RuntimeError(
                            "guide keep-local reconciliation staging failed: "
                            f"{keep_resolution!r}"
                        )
                    keep_rows, _ = pull_core_guide(delta_db, gateway_port)
                    keep_row = keep_rows.get(keep_guide_id, {})
                    if (
                        keep_row.get("body") != keep_delta_body
                        or keep_row.get("pending_sync") is not False
                        or keep_row.get("sync_error") is not None
                    ):
                        raise RuntimeError(
                            "guide keep-local reconciliation did not synchronize exactly: "
                            f"{keep_rows!r}"
                        )
                    keep_guide_state = psql_scalar(
                        pg_port,
                        "select (select count(*) from public.portal_guide_lines "
                        f"where user_id = '{CORE_USER_ID}' and id = '{keep_guide_id}' "
                        f"and body = '{keep_delta_body}' and archived_at is null) || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and coll = 'portal_guide_lines' "
                        f"and row_id = '{keep_guide_id}')",
                    )
                    if keep_guide_state != "1|3":
                        raise RuntimeError(
                            "guide keep-local authoritative state failed: "
                            f"{keep_guide_state}"
                        )

                    archived_guide_base = "archived resolution base line"
                    archived_created = run_core_example(
                        gamma_db, "guide-add", gateway_port, archived_guide_base
                    )
                    archived_guide_id = archived_created.get("guide_line_id")
                    if not archived_guide_id or archived_created.get("pending_after_sync"):
                        raise RuntimeError(
                            f"archived-resolution guide create failed: {archived_created!r}"
                        )
                    pull_core_guide(delta_db, gateway_port)
                    archived_delta_body = "delta kept over archived guide line"
                    run_core_example(gamma_db, "guide-remove", gateway_port, archived_guide_id)
                    pull_core_guide(gamma_db, gateway_port)
                    run_core_example(
                        delta_db,
                        "guide-edit",
                        gateway_port,
                        archived_guide_id,
                        archived_delta_body,
                    )
                    archived_conflict_rows, _ = pull_core_guide(delta_db, gateway_port)
                    archived_conflict = archived_conflict_rows.get(archived_guide_id, {})
                    if archived_conflict.get("sync_error") != "sync_conflict":
                        raise RuntimeError(
                            "archived guide conflict staging failed: "
                            f"{archived_conflict_rows!r}"
                        )
                    archived_resolution = run_core_example(
                        delta_db, "guide-keep-local", gateway_port, archived_guide_id
                    )
                    if (
                        archived_resolution.get("visible") is not True
                        or archived_resolution.get("body") != archived_delta_body
                        or archived_resolution.get("pending_sync") is not True
                        or archived_resolution.get("sync_error") is not None
                    ):
                        raise RuntimeError(
                            "archived guide keep-local reconciliation failed: "
                            f"{archived_resolution!r}"
                        )
                    archived_rows, _ = pull_core_guide(delta_db, gateway_port)
                    archived_row = archived_rows.get(archived_guide_id, {})
                    if (
                        archived_row.get("body") != archived_delta_body
                        or archived_row.get("pending_sync") is not False
                        or archived_row.get("sync_error") is not None
                    ):
                        raise RuntimeError(
                            "archived guide keep-local did not synchronize exactly: "
                            f"{archived_rows!r}"
                        )
                    archived_guide_state = psql_scalar(
                        pg_port,
                        "select (select count(*) from public.portal_guide_lines "
                        f"where user_id = '{CORE_USER_ID}' and id = '{archived_guide_id}' "
                        f"and body = '{archived_delta_body}' and archived_at is null) || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and coll = 'portal_guide_lines' "
                        f"and row_id = '{archived_guide_id}')",
                    )
                    if archived_guide_state != "1|3":
                        raise RuntimeError(
                            "archived guide resolution authoritative state failed: "
                            f"{archived_guide_state}"
                        )
                    archived_local_base = "local archive resolution base"
                    archived_local_created = run_core_example(
                        gamma_db, "guide-add", gateway_port, archived_local_base
                    )
                    archived_local_id = archived_local_created.get("guide_line_id")
                    if not archived_local_id or archived_local_created.get("pending_after_sync"):
                        raise RuntimeError(
                            f"local-archive resolution guide create failed: {archived_local_created!r}"
                        )
                    pull_core_guide(delta_db, gateway_port)
                    archived_local_gamma_body = "gamma admitted over local archive"
                    run_core_example(
                        gamma_db,
                        "guide-edit",
                        gateway_port,
                        archived_local_id,
                        archived_local_gamma_body,
                    )
                    run_core_example(delta_db, "guide-remove", gateway_port, archived_local_id)
                    pull_core_guide(gamma_db, gateway_port)
                    pull_core_guide(delta_db, gateway_port)
                    archived_local_resolution = run_core_example(
                        delta_db, "guide-keep-local", gateway_port, archived_local_id
                    )
                    if archived_local_resolution.get("visible") is not False:
                        raise RuntimeError(
                            "local-archive guide keep-local reconciliation failed: "
                            f"{archived_local_resolution!r}"
                        )
                    archived_local_rows, _ = pull_core_guide(delta_db, gateway_port)
                    if archived_local_id in archived_local_rows:
                        raise RuntimeError(
                            "kept local guide archive became visible after sync: "
                            f"{archived_local_rows!r}"
                        )
                    archived_local_state = psql_scalar(
                        pg_port,
                        "select (select count(*) from public.portal_guide_lines "
                        f"where user_id = '{CORE_USER_ID}' and id = '{archived_local_id}' "
                        f"and body = '{archived_local_base}' and archived_at is not null) || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and coll = 'portal_guide_lines' "
                        f"and row_id = '{archived_local_id}')",
                    )
                    if archived_local_state != "1|3":
                        raise RuntimeError(
                            "local-archive guide resolution authoritative state failed: "
                            f"{archived_local_state}"
                        )

                    matching_archive_base = "matching archive resolution base"
                    matching_created = run_core_example(
                        gamma_db, "guide-add", gateway_port, matching_archive_base
                    )
                    matching_guide_id = matching_created.get("guide_line_id")
                    if not matching_guide_id or matching_created.get("pending_after_sync"):
                        raise RuntimeError(
                            f"matching-archive guide create failed: {matching_created!r}"
                        )
                    pull_core_guide(delta_db, gateway_port)
                    run_core_example(gamma_db, "guide-remove", gateway_port, matching_guide_id)
                    run_core_example(delta_db, "guide-remove", gateway_port, matching_guide_id)
                    pull_core_guide(gamma_db, gateway_port)
                    pull_core_guide(delta_db, gateway_port)
                    matching_resolution = run_core_example(
                        delta_db, "guide-use-server", gateway_port, matching_guide_id
                    )
                    if matching_resolution.get("visible") is not False:
                        raise RuntimeError(
                            "matching-archive guide use-server reconciliation failed: "
                            f"{matching_resolution!r}"
                        )
                    pull_core_guide(delta_db, gateway_port)
                    matching_archive_state = psql_scalar(
                        pg_port,
                        "select (select count(*) from public.portal_guide_lines "
                        f"where user_id = '{CORE_USER_ID}' and id = '{matching_guide_id}' "
                        f"and body = '{matching_archive_base}' and archived_at is not null) || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and coll = 'portal_guide_lines' "
                        f"and row_id = '{matching_guide_id}')",
                    )
                    if matching_archive_state != "1|2":
                        raise RuntimeError(
                            "matching-archive guide resolution mutated or lost authoritative state: "
                            f"{matching_archive_state}"
                        )

                    print(
                        "wellness core guide conflict-resolution probe: "
                        + json.dumps(
                            {
                                "use_server_line_id": visible_guide_id,
                                "use_server_body": visible_gamma_body,
                                "keep_local_line_id": keep_guide_id,
                                "keep_local_body": keep_delta_body,
                                "archived_keep_local_line_id": archived_guide_id,
                                "archived_keep_local_body": archived_delta_body,
                                "local_archive_keep_line_id": archived_local_id,
                                "local_archive_kept": True,
                                "matching_archive_use_server_line_id": matching_guide_id,
                                "matching_archive_without_network_mutation": True,
                            },
                            sort_keys=True,
                        )
                        + " state="
                        + f"{use_server_state}|{keep_guide_state}|{archived_guide_state}|{archived_local_state}|{matching_archive_state}"
                    )

                    run_core_example(gamma_db, "guide-share", gateway_port, "s1")
                    gamma_guide_rows, gamma_guide_shared = pull_core_guide(gamma_db, gateway_port)
                    if "s1" not in gamma_guide_shared:
                        raise RuntimeError(
                            "initial guide section share did not synchronize: "
                            f"{gamma_guide_shared!r} {gamma_guide_rows!r}"
                        )
                    _, delta_guide_shared = pull_core_guide(delta_db, gateway_port)
                    if "s1" not in delta_guide_shared:
                        raise RuntimeError(
                            "initial guide section share did not converge: "
                            f"{delta_guide_shared!r}"
                        )
                    run_core_example(gamma_db, "guide-unshare", gateway_port, "s1")
                    run_core_example(delta_db, "guide-share", gateway_port, "s1")
                    _, gamma_section_shared = pull_core_guide(gamma_db, gateway_port)
                    _, delta_section_shared = pull_core_guide(delta_db, gateway_port)
                    _, gamma_section_final = pull_core_guide(gamma_db, gateway_port)
                    if "s1" in gamma_section_shared or "s1" in gamma_section_final:
                        raise RuntimeError(
                            "the first admitted guide section unshare did not remain authoritative: "
                            f"{gamma_section_shared!r} {gamma_section_final!r}"
                        )
                    section_conflict_state = psql_scalar(
                        pg_port,
                        "select (select count(*) from public.portal_guide_sections "
                        f"where user_id = '{CORE_USER_ID}' and section = 's1' "
                        "and mira_shared_at is null) || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and coll = 'portal_guide_sections' "
                        "and row_id = 's1')",
                    )
                    if section_conflict_state != "1|2":
                        raise RuntimeError(
                            "same-row stale guide section share was not rejected as a conflict: "
                            f"{section_conflict_state}; delta shared {delta_section_shared!r}"
                        )
                    print(
                        "wellness core same-row guide section conflict probe: "
                        + json.dumps(
                            {
                                "section": "s1",
                                "authoritative_shared": False,
                                "stale_share_rejected": True,
                            },
                            sort_keys=True,
                        )
                        + f" state={section_conflict_state}"
                    )

                    habit_created = run_core_example(
                        gamma_db, "habit-add", gateway_port, "shared habit"
                    )
                    habit_id = habit_created.get("habit_id")
                    if not habit_id or habit_created.get("pending_after_sync"):
                        raise RuntimeError(f"shared habit create failed: {habit_created!r}")
                    delta_habits = pull_core_habits(delta_db, gateway_port)
                    delta_habit = delta_habits.get(habit_id)
                    if (
                        delta_habit is None
                        or delta_habit.get("name") != "shared habit"
                        or delta_habit.get("pending_sync")
                    ):
                        raise RuntimeError(
                            "shared habit did not converge to the second device: "
                            f"{delta_habits!r}"
                        )

                    habit_small = "gamma offline habit edit"
                    gamma_habit_edit = run_core_example(
                        gamma_db, "habit-small", gateway_port, habit_id, habit_small
                    )
                    delta_habit_remove = run_core_example(
                        delta_db, "habit-remove", gateway_port, habit_id
                    )
                    if (
                        gamma_habit_edit.get("edited_habit_id") != habit_id
                        or delta_habit_remove.get("removed_habit_id") != habit_id
                    ):
                        raise RuntimeError(
                            "same-row habit mutation staging failed: "
                            f"{gamma_habit_edit!r} {delta_habit_remove!r}"
                        )
                    gamma_after_habit_edit = pull_core_habits(gamma_db, gateway_port)
                    delta_after_habit_remove = pull_core_habits(delta_db, gateway_port)
                    gamma_habit_final = pull_core_habits(gamma_db, gateway_port)
                    gamma_habit = gamma_after_habit_edit.get(habit_id, {})
                    gamma_final_habit = gamma_habit_final.get(habit_id, {})
                    if (
                        gamma_habit.get("small_version") != habit_small
                        or gamma_habit.get("pending_sync")
                        or gamma_final_habit.get("small_version") != habit_small
                        or gamma_final_habit.get("pending_sync")
                    ):
                        raise RuntimeError(
                            "the first admitted same-row habit edit did not remain authoritative: "
                            f"{gamma_after_habit_edit!r} {gamma_habit_final!r}"
                        )
                    habit_conflict_state = psql_scalar(
                        pg_port,
                        "select (select count(*) from public.portal_habits "
                        f"where user_id = '{CORE_USER_ID}' and id = '{habit_id}' "
                        f"and small_version = '{habit_small}' and archived_at is null) || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and coll = 'portal_habits' "
                        f"and row_id = '{habit_id}')",
                    )
                    if habit_conflict_state != "1|2":
                        raise RuntimeError(
                            "same-row stale habit removal was not rejected as a conflict: "
                            f"{habit_conflict_state}; delta rows {delta_after_habit_remove!r}"
                        )
                    print(
                        "wellness core same-row habit conflict probe: "
                        + json.dumps(
                            {
                                "habit_id": habit_id,
                                "authoritative_small_version": habit_small,
                                "stale_remove_rejected": True,
                            },
                            sort_keys=True,
                        )
                        + f" state={habit_conflict_state}"
                    )

                    visible_habit_created = run_core_example(
                        gamma_db, "habit-add", gateway_port, "visible conflict habit"
                    )
                    visible_habit_id = visible_habit_created.get("habit_id")
                    if not visible_habit_id or visible_habit_created.get("pending_after_sync"):
                        raise RuntimeError(
                            f"visible habit conflict setup create failed: {visible_habit_created!r}"
                        )
                    pull_core_habits(delta_db, gateway_port)
                    run_core_example(
                        gamma_db,
                        "habit-small",
                        gateway_port,
                        visible_habit_id,
                        "gamma visible small",
                    )
                    run_core_example(
                        delta_db,
                        "habit-small",
                        gateway_port,
                        visible_habit_id,
                        "delta visible small",
                    )
                    pull_core_habits(gamma_db, gateway_port)
                    delta_visible_habits = pull_core_habits(delta_db, gateway_port)
                    delta_visible_habit = delta_visible_habits.get(visible_habit_id, {})
                    visible_habit_expected = {
                        "small_version": "delta visible small",
                        "habit_sync_error": "sync_conflict",
                        "habit_pending_sync": True,
                        "tick_sync_error": None,
                        "tick_pending_sync": False,
                    }
                    if any(
                        key not in delta_visible_habit or delta_visible_habit[key] != value
                        for key, value in visible_habit_expected.items()
                    ):
                        raise RuntimeError(
                            "habit conflict visibility was not exposed independently by the real core: "
                            f"{delta_visible_habit!r}"
                        )
                    print(
                        "wellness core habit conflict-visibility probe: "
                        + json.dumps(
                            {
                                "habit_id": visible_habit_id,
                                "habit_pending_sync": delta_visible_habit.get("habit_pending_sync"),
                                "habit_sync_error": delta_visible_habit.get("habit_sync_error"),
                                "independent_tick_clean": True,
                                "local_small_version": "delta visible small",
                                "tick_pending_sync": delta_visible_habit.get("tick_pending_sync"),
                                "tick_sync_error": delta_visible_habit.get("tick_sync_error"),
                            },
                            sort_keys=True,
                        )
                    )

                    visible_use_before = int(
                        psql_scalar(pg_port, habit_receipt_count_sql(CORE_USER_ID, visible_habit_id))
                    )
                    visible_use_resolution = run_core_example(
                        delta_db, "habit-use-server", gateway_port, visible_habit_id
                    )
                    if (
                        visible_use_resolution.get("visible") is not True
                        or visible_use_resolution.get("small_version") != "gamma visible small"
                        or visible_use_resolution.get("pending_sync") is not False
                        or visible_use_resolution.get("habit_pending_sync") is not False
                        or visible_use_resolution.get("habit_sync_error") is not None
                    ):
                        raise RuntimeError(
                            "habit use-server reconciliation failed: "
                            f"{visible_use_resolution!r}"
                        )
                    visible_use_rows = pull_core_habits(delta_db, gateway_port)
                    visible_use_after = int(
                        psql_scalar(pg_port, habit_receipt_count_sql(CORE_USER_ID, visible_habit_id))
                    )
                    visible_use_server_state = psql_scalar(
                        pg_port,
                        "select (select count(*) from public.portal_habits "
                        f"where user_id = '{CORE_USER_ID}' and id = '{visible_habit_id}' "
                        "and small_version = 'gamma visible small' and archived_at is null)",
                    )
                    if (
                        visible_use_after != visible_use_before
                        or visible_use_server_state != "1"
                        or visible_use_rows.get(visible_habit_id, {}).get("small_version")
                        != "gamma visible small"
                    ):
                        raise RuntimeError(
                            "habit use-server reconciliation mutated or diverged: "
                            f"before={visible_use_before} after={visible_use_after} "
                            f"server={visible_use_server_state} rows={visible_use_rows!r}"
                        )

                    keep_habit_created = run_core_example(
                        gamma_db, "habit-add", gateway_port, "keep-local conflict habit"
                    )
                    keep_habit_id = keep_habit_created.get("habit_id")
                    if not keep_habit_id or keep_habit_created.get("pending_after_sync"):
                        raise RuntimeError(
                            f"keep-local habit setup create failed: {keep_habit_created!r}"
                        )
                    pull_core_habits(delta_db, gateway_port)
                    run_core_example(
                        gamma_db, "habit-small", gateway_port, keep_habit_id, "gamma keep small"
                    )
                    run_core_example(
                        delta_db, "habit-small", gateway_port, keep_habit_id, "delta keep small"
                    )
                    pull_core_habits(gamma_db, gateway_port)
                    keep_conflict_rows = pull_core_habits(delta_db, gateway_port)
                    if keep_conflict_rows.get(keep_habit_id, {}).get("habit_sync_error") != "sync_conflict":
                        raise RuntimeError(
                            f"keep-local habit conflict staging failed: {keep_conflict_rows!r}"
                        )
                    keep_before = int(
                        psql_scalar(pg_port, habit_receipt_count_sql(CORE_USER_ID, keep_habit_id))
                    )
                    keep_resolution = run_core_example(
                        delta_db, "habit-keep-local", gateway_port, keep_habit_id
                    )
                    if (
                        keep_resolution.get("visible") is not True
                        or keep_resolution.get("small_version") != "delta keep small"
                        or keep_resolution.get("pending_sync") is not True
                        or keep_resolution.get("habit_pending_sync") is not True
                        or keep_resolution.get("habit_sync_error") is not None
                    ):
                        raise RuntimeError(
                            f"habit keep-local reconciliation staging failed: {keep_resolution!r}"
                        )
                    keep_rows = pull_core_habits(delta_db, gateway_port)
                    keep_after = int(
                        psql_scalar(pg_port, habit_receipt_count_sql(CORE_USER_ID, keep_habit_id))
                    )
                    keep_server_state = psql_scalar(
                        pg_port,
                        "select (select count(*) from public.portal_habits "
                        f"where user_id = '{CORE_USER_ID}' and id = '{keep_habit_id}' "
                        "and small_version = 'delta keep small' and archived_at is null)",
                    )
                    if (
                        keep_after != keep_before + 1
                        or keep_server_state != "1"
                        or keep_rows.get(keep_habit_id, {}).get("habit_pending_sync") is not False
                    ):
                        raise RuntimeError(
                            "habit keep-local did not synchronize as one new operation: "
                            f"before={keep_before} after={keep_after} "
                            f"server={keep_server_state} rows={keep_rows!r}"
                        )
                    print(
                        "wellness core habit-row resolution probe: "
                        + json.dumps(
                            {
                                "keep_local_habit_id": keep_habit_id,
                                "keep_local_new_operations": 1,
                                "use_server_habit_id": visible_habit_id,
                                "use_server_new_operations": 0,
                            },
                            sort_keys=True,
                        )
                    )

                    remove_before = int(
                        psql_scalar(pg_port, habit_receipt_count_sql(CORE_USER_ID, habit_id))
                    )
                    remove_resolution = run_core_example(
                        delta_db, "habit-keep-local", gateway_port, habit_id
                    )
                    if remove_resolution.get("visible") is not False:
                        raise RuntimeError(
                            "conflicted habit removal keep-local did not stay hidden before sync: "
                            f"{remove_resolution!r}"
                        )
                    pull_core_habits(delta_db, gateway_port)
                    remove_after = int(
                        psql_scalar(pg_port, habit_receipt_count_sql(CORE_USER_ID, habit_id))
                    )
                    remove_server_state = psql_scalar(
                        pg_port,
                        "select count(*) from public.portal_habits "
                        f"where user_id = '{CORE_USER_ID}' and id = '{habit_id}' "
                        "and archived_at is not null",
                    )
                    gamma_removed_rows = pull_core_habits(gamma_db, gateway_port)
                    if (
                        remove_after != remove_before + 1
                        or remove_server_state != "1"
                        or habit_id in gamma_removed_rows
                    ):
                        raise RuntimeError(
                            "conflicted habit removal did not synchronize as one new operation: "
                            f"before={remove_before} after={remove_after} "
                            f"server={remove_server_state} rows={gamma_removed_rows!r}"
                        )

                    restore_created = run_core_example(
                        gamma_db, "habit-add", gateway_port, "restore conflict habit"
                    )
                    restore_habit_id = restore_created.get("habit_id")
                    if not restore_habit_id or restore_created.get("pending_after_sync"):
                        raise RuntimeError(
                            f"restore habit setup create failed: {restore_created!r}"
                        )
                    pull_core_habits(delta_db, gateway_port)
                    run_core_example(
                        gamma_db, "habit-small", gateway_port, restore_habit_id, "restore server small"
                    )
                    run_core_example(delta_db, "habit-remove", gateway_port, restore_habit_id)
                    pull_core_habits(gamma_db, gateway_port)
                    restore_conflict_rows = pull_core_habits(delta_db, gateway_port)
                    if restore_habit_id in restore_conflict_rows:
                        raise RuntimeError(
                            "conflicted local habit removal should stay hidden before resolution: "
                            f"{restore_conflict_rows!r}"
                        )
                    restore_before = int(
                        psql_scalar(pg_port, habit_receipt_count_sql(CORE_USER_ID, restore_habit_id))
                    )
                    restore_resolution = run_core_example(
                        delta_db, "habit-use-server", gateway_port, restore_habit_id
                    )
                    if (
                        restore_resolution.get("visible") is not True
                        or restore_resolution.get("small_version") != "restore server small"
                        or restore_resolution.get("habit_pending_sync") is not False
                    ):
                        raise RuntimeError(
                            f"habit use-server restoration failed: {restore_resolution!r}"
                        )
                    restore_rows = pull_core_habits(delta_db, gateway_port)
                    restore_after = int(
                        psql_scalar(pg_port, habit_receipt_count_sql(CORE_USER_ID, restore_habit_id))
                    )
                    if (
                        restore_after != restore_before
                        or restore_rows.get(restore_habit_id, {}).get("small_version")
                        != "restore server small"
                    ):
                        raise RuntimeError(
                            "habit use-server restoration mutated or diverged: "
                            f"before={restore_before} after={restore_after} rows={restore_rows!r}"
                        )

                    archived_created = run_core_example(
                        gamma_db, "habit-add", gateway_port, "authoritative archived habit"
                    )
                    archived_habit_id = archived_created.get("habit_id")
                    if not archived_habit_id or archived_created.get("pending_after_sync"):
                        raise RuntimeError(
                            f"archived habit setup create failed: {archived_created!r}"
                        )
                    pull_core_habits(delta_db, gateway_port)
                    run_core_example(gamma_db, "habit-remove", gateway_port, archived_habit_id)
                    run_core_example(
                        delta_db, "habit-small", gateway_port, archived_habit_id, "local active edit"
                    )
                    pull_core_habits(gamma_db, gateway_port)
                    archived_conflict_rows = pull_core_habits(delta_db, gateway_port)
                    if archived_conflict_rows.get(archived_habit_id, {}).get("habit_sync_error") != "sync_conflict":
                        raise RuntimeError(
                            "server-archived habit conflict staging failed: "
                            f"{archived_conflict_rows!r}"
                        )
                    archived_before = int(
                        psql_scalar(pg_port, habit_receipt_count_sql(CORE_USER_ID, archived_habit_id))
                    )
                    archived_resolution = run_core_example(
                        delta_db, "habit-use-server", gateway_port, archived_habit_id
                    )
                    if archived_resolution.get("visible") is not False:
                        raise RuntimeError(
                            "authoritative habit archive was not accepted as hidden: "
                            f"{archived_resolution!r}"
                        )
                    archived_rows = pull_core_habits(delta_db, gateway_port)
                    archived_after = int(
                        psql_scalar(pg_port, habit_receipt_count_sql(CORE_USER_ID, archived_habit_id))
                    )
                    archived_server_state = psql_scalar(
                        pg_port,
                        "select count(*) from public.portal_habits "
                        f"where user_id = '{CORE_USER_ID}' and id = '{archived_habit_id}' "
                        "and archived_at is not null",
                    )
                    if (
                        archived_after != archived_before
                        or archived_server_state != "1"
                        or archived_habit_id in archived_rows
                    ):
                        raise RuntimeError(
                            "authoritative habit archive resolution mutated or reappeared: "
                            f"before={archived_before} after={archived_after} "
                            f"server={archived_server_state} rows={archived_rows!r}"
                        )
                    print(
                        "wellness core habit-archive resolution probe: "
                        + json.dumps(
                            {
                                "accepted_archive_habit_id": archived_habit_id,
                                "accepted_archive_new_operations": 0,
                                "kept_removal_habit_id": habit_id,
                                "kept_removal_new_operations": 1,
                                "restored_habit_id": restore_habit_id,
                                "restored_new_operations": 0,
                            },
                            sort_keys=True,
                        )
                    )

                    tick_habit_created = run_core_example(
                        gamma_db, "habit-add", gateway_port, "tick shared habit"
                    )
                    tick_habit_id = tick_habit_created.get("habit_id")
                    if not tick_habit_id or tick_habit_created.get("pending_after_sync"):
                        raise RuntimeError(
                            f"shared tick habit create failed: {tick_habit_created!r}"
                        )
                    pull_core_habits(gamma_db, gateway_port)
                    delta_tick_habits = pull_core_habits(delta_db, gateway_port)
                    if tick_habit_id not in delta_tick_habits:
                        raise RuntimeError(
                            "shared tick habit did not converge to the second device: "
                            f"{delta_tick_habits!r}"
                        )
                    tick_day = time.strftime("%Y-%m-%d", time.gmtime())
                    run_core_example(
                        gamma_db, "tick-tick", gateway_port, tick_habit_id, tick_day
                    )
                    gamma_tick_created = pull_core_habits(gamma_db, gateway_port)
                    gamma_tick = gamma_tick_created.get(tick_habit_id, {})
                    if not gamma_tick.get("done") or gamma_tick.get("pending_sync"):
                        raise RuntimeError(
                            f"initial real-core tick did not synchronize cleanly: {gamma_tick!r}"
                        )
                    delta_tick_created = pull_core_habits(delta_db, gateway_port)
                    delta_tick = delta_tick_created.get(tick_habit_id, {})
                    if not delta_tick.get("done") or delta_tick.get("pending_sync"):
                        raise RuntimeError(
                            f"initial real-core tick did not converge cleanly: {delta_tick!r}"
                        )

                    run_core_example(
                        gamma_db, "tick-untick", gateway_port, tick_habit_id, tick_day
                    )
                    run_core_example(
                        delta_db, "tick-tick", gateway_port, tick_habit_id, tick_day
                    )
                    gamma_after_tick_untick = pull_core_habits(gamma_db, gateway_port)
                    delta_after_tick_retick = pull_core_habits(delta_db, gateway_port)
                    gamma_tick_final = pull_core_habits(gamma_db, gateway_port)
                    gamma_untick = gamma_after_tick_untick.get(tick_habit_id, {})
                    gamma_final_tick = gamma_tick_final.get(tick_habit_id, {})
                    if (
                        gamma_untick.get("done")
                        or gamma_untick.get("pending_sync")
                        or gamma_final_tick.get("done")
                        or gamma_final_tick.get("pending_sync")
                    ):
                        raise RuntimeError(
                            "the first admitted same-row untick did not remain authoritative: "
                            f"{gamma_after_tick_untick!r} {gamma_tick_final!r}"
                        )
                    delta_conflict_tick = delta_after_tick_retick.get(tick_habit_id, {})
                    if (
                        not delta_conflict_tick.get("done")
                        or not delta_conflict_tick.get("pending_sync")
                    ):
                        raise RuntimeError(
                            "the conflicting stale retick was not preserved pending on its device: "
                            f"{delta_after_tick_retick!r}"
                        )
                    tick_conflict_state = psql_scalar(
                        pg_port,
                        "select (select count(*) from public.portal_habit_logs "
                        f"where user_id = '{CORE_USER_ID}' and habit_id = '{tick_habit_id}' "
                        f"and day = '{tick_day}') || '|' || "
                        "(select present::int from public.portal_habit_log_states "
                        f"where user_id = '{CORE_USER_ID}' and habit_id = '{tick_habit_id}' "
                        f"and day = '{tick_day}') || '|' || "
                        f"({tick_receipt_count_sql(CORE_USER_ID, tick_habit_id, tick_day)})",
                    )
                    if tick_conflict_state != "0|0|2":
                        raise RuntimeError(
                            "same-row stale retick was not rejected as a conflict: "
                            f"{tick_conflict_state}"
                        )
                    tick_visibility_expected = {
                        "tick_sync_error": "sync_conflict",
                        "tick_pending_sync": True,
                        "habit_sync_error": None,
                        "habit_pending_sync": False,
                    }
                    if any(
                        key not in delta_conflict_tick or delta_conflict_tick[key] != value
                        for key, value in tick_visibility_expected.items()
                    ):
                        raise RuntimeError(
                            "habit-tick conflict visibility was not exposed independently by the real core: "
                            f"{delta_conflict_tick!r}"
                        )
                    print(
                        "wellness core same-row habit-tick conflict probe: "
                        + json.dumps(
                            {
                                "habit_id": tick_habit_id,
                                "day": tick_day,
                                "authoritative_done": False,
                                "stale_retick_rejected": True,
                            },
                            sort_keys=True,
                        )
                        + f" state={tick_conflict_state}"
                    )
                    print(
                        "wellness core habit-tick conflict-visibility probe: "
                        + json.dumps(
                            {
                                "habit_id": tick_habit_id,
                                "day": tick_day,
                                "habit_pending_sync": delta_conflict_tick.get("habit_pending_sync"),
                                "habit_sync_error": delta_conflict_tick.get("habit_sync_error"),
                                "independent_habit_clean": True,
                                "local_done": True,
                                "tick_pending_sync": delta_conflict_tick.get("tick_pending_sync"),
                                "tick_sync_error": delta_conflict_tick.get("tick_sync_error"),
                            },
                            sort_keys=True,
                        )
                    )

                    tick_use_before = int(
                        psql_scalar(
                            pg_port,
                            tick_receipt_count_sql(CORE_USER_ID, tick_habit_id, tick_day),
                        )
                    )
                    tick_use_resolution = run_core_example(
                        delta_db,
                        "habit-tick-use-server",
                        gateway_port,
                        tick_habit_id,
                        tick_day,
                    )
                    if (
                        tick_use_resolution.get("done") is not False
                        or tick_use_resolution.get("tick_pending_sync") is not False
                        or tick_use_resolution.get("tick_sync_error") is not None
                    ):
                        raise RuntimeError(
                            f"habit tick use-server reconciliation failed: {tick_use_resolution!r}"
                        )
                    tick_use_rows = pull_core_habits(delta_db, gateway_port)
                    tick_use_after = int(
                        psql_scalar(
                            pg_port,
                            tick_receipt_count_sql(CORE_USER_ID, tick_habit_id, tick_day),
                        )
                    )
                    if (
                        tick_use_after != tick_use_before
                        or tick_use_rows.get(tick_habit_id, {}).get("done") is not False
                        or tick_use_rows.get(tick_habit_id, {}).get("tick_pending_sync") is not False
                    ):
                        raise RuntimeError(
                            "habit tick use-server reconciliation mutated or diverged: "
                            f"before={tick_use_before} after={tick_use_after} rows={tick_use_rows!r}"
                        )

                    keep_tick_created = run_core_example(
                        gamma_db, "habit-add", gateway_port, "keep-local tick habit"
                    )
                    keep_tick_habit_id = keep_tick_created.get("habit_id")
                    if not keep_tick_habit_id or keep_tick_created.get("pending_after_sync"):
                        raise RuntimeError(
                            f"keep-local tick habit create failed: {keep_tick_created!r}"
                        )
                    pull_core_habits(delta_db, gateway_port)
                    run_core_example(
                        gamma_db, "tick-tick", gateway_port, keep_tick_habit_id, tick_day
                    )
                    pull_core_habits(gamma_db, gateway_port)
                    pull_core_habits(delta_db, gateway_port)
                    run_core_example(
                        gamma_db, "tick-untick", gateway_port, keep_tick_habit_id, tick_day
                    )
                    run_core_example(
                        delta_db, "tick-tick", gateway_port, keep_tick_habit_id, tick_day
                    )
                    pull_core_habits(gamma_db, gateway_port)
                    keep_tick_conflict_rows = pull_core_habits(delta_db, gateway_port)
                    keep_tick_conflict = keep_tick_conflict_rows.get(keep_tick_habit_id, {})
                    if keep_tick_conflict.get("tick_sync_error") != "sync_conflict":
                        raise RuntimeError(
                            "keep-local tick conflict staging failed: "
                            f"{keep_tick_conflict_rows!r}"
                        )
                    keep_tick_before = int(
                        psql_scalar(
                            pg_port,
                            tick_receipt_count_sql(CORE_USER_ID, keep_tick_habit_id, tick_day),
                        )
                    )
                    keep_tick_resolution = run_core_example(
                        delta_db,
                        "habit-tick-keep-local",
                        gateway_port,
                        keep_tick_habit_id,
                        tick_day,
                    )
                    if (
                        keep_tick_resolution.get("done") is not True
                        or keep_tick_resolution.get("tick_pending_sync") is not True
                        or keep_tick_resolution.get("tick_sync_error") is not None
                    ):
                        raise RuntimeError(
                            "habit tick keep-local reconciliation staging failed: "
                            f"{keep_tick_resolution!r}"
                        )
                    keep_tick_rows = pull_core_habits(delta_db, gateway_port)
                    keep_tick_after = int(
                        psql_scalar(
                            pg_port,
                            tick_receipt_count_sql(CORE_USER_ID, keep_tick_habit_id, tick_day),
                        )
                    )
                    keep_tick_server_state = psql_scalar(
                        pg_port,
                        "select (select count(*) from public.portal_habit_logs "
                        f"where user_id = '{CORE_USER_ID}' and habit_id = '{keep_tick_habit_id}' "
                        f"and day = '{tick_day}') || '|' || "
                        "(select present::int from public.portal_habit_log_states "
                        f"where user_id = '{CORE_USER_ID}' and habit_id = '{keep_tick_habit_id}' "
                        f"and day = '{tick_day}')",
                    )
                    if (
                        keep_tick_after != keep_tick_before + 1
                        or keep_tick_server_state != "1|1"
                        or keep_tick_rows.get(keep_tick_habit_id, {}).get("done") is not True
                        or keep_tick_rows.get(keep_tick_habit_id, {}).get("tick_pending_sync")
                        is not False
                    ):
                        raise RuntimeError(
                            "habit tick keep-local did not synchronize as one new operation: "
                            f"before={keep_tick_before} after={keep_tick_after} "
                            f"server={keep_tick_server_state} rows={keep_tick_rows!r}"
                        )

                    old_tick_day = time.strftime(
                        "%Y-%m-%d", time.gmtime(time.time() - 30 * 24 * 60 * 60)
                    )
                    old_tick_created = run_core_example(
                        gamma_db, "habit-add", gateway_port, "out-of-window tick habit"
                    )
                    old_tick_habit_id = old_tick_created.get("habit_id")
                    if not old_tick_habit_id or old_tick_created.get("pending_after_sync"):
                        raise RuntimeError(
                            f"out-of-window tick habit create failed: {old_tick_created!r}"
                        )
                    pull_core_habits(delta_db, gateway_port)
                    run_core_example(
                        gamma_db, "tick-tick", gateway_port, old_tick_habit_id, old_tick_day
                    )
                    pull_core_habits(gamma_db, gateway_port)
                    run_core_example(
                        gamma_db, "tick-untick", gateway_port, old_tick_habit_id, old_tick_day
                    )
                    pull_core_habits(gamma_db, gateway_port)
                    run_core_example(
                        delta_db, "tick-tick", gateway_port, old_tick_habit_id, old_tick_day
                    )
                    pull_core_habits(delta_db, gateway_port)
                    old_tick_state = run_core_example(
                        delta_db, "tick-state", gateway_port, old_tick_habit_id, old_tick_day
                    )
                    if old_tick_state.get("done") is not True or old_tick_state.get("pending") is not True:
                        raise RuntimeError(
                            "out-of-window tick conflict staging failed: "
                            f"{old_tick_state!r}"
                        )
                    old_tick_before = int(
                        psql_scalar(
                            pg_port,
                            tick_receipt_count_sql(CORE_USER_ID, old_tick_habit_id, old_tick_day),
                        )
                    )
                    old_tick_resolution = run_core_example(
                        delta_db,
                        "habit-tick-use-server",
                        gateway_port,
                        old_tick_habit_id,
                        old_tick_day,
                    )
                    if (
                        old_tick_resolution.get("done") is not False
                        or old_tick_resolution.get("tick_pending_sync") is not False
                        or old_tick_resolution.get("tick_sync_error") is not None
                    ):
                        raise RuntimeError(
                            "out-of-window habit tick use-server reconciliation failed: "
                            f"{old_tick_resolution!r}"
                        )
                    pull_core_habits(delta_db, gateway_port)
                    old_tick_after = int(
                        psql_scalar(
                            pg_port,
                            tick_receipt_count_sql(CORE_USER_ID, old_tick_habit_id, old_tick_day),
                        )
                    )
                    if old_tick_after != old_tick_before:
                        raise RuntimeError(
                            "out-of-window habit tick use-server mutated the server: "
                            f"before={old_tick_before} after={old_tick_after}"
                        )
                    print(
                        "wellness core habit-tick resolution probe: "
                        + json.dumps(
                            {
                                "keep_local_day": tick_day,
                                "keep_local_habit_id": keep_tick_habit_id,
                                "keep_local_new_operations": 1,
                                "out_of_window_day": old_tick_day,
                                "out_of_window_habit_id": old_tick_habit_id,
                                "out_of_window_new_operations": 0,
                                "targeted_read_outside_window": True,
                                "use_server_day": tick_day,
                                "use_server_habit_id": tick_habit_id,
                                "use_server_new_operations": 0,
                            },
                            sort_keys=True,
                        )
                    )

                    independent_checkin_day = "2026-11-15"
                    independent_created = run_core_example(
                        gamma_db, "checkin-add", gateway_port, independent_checkin_day
                    )
                    if independent_created.get("pending_after_sync"):
                        raise RuntimeError(
                            f"shared independent check-in create failed: {independent_created!r}"
                        )
                    delta_independent = pull_core_checkins(delta_db, gateway_port)
                    if independent_checkin_day not in delta_independent:
                        raise RuntimeError(
                            "shared check-in did not converge before the independent-group drill: "
                            f"{delta_independent!r}"
                        )
                    run_core_example(
                        gamma_db, "mode-set", gateway_port, independent_checkin_day, "low"
                    )
                    run_core_example(
                        delta_db, "checkin-edit", gateway_port, independent_checkin_day, "5"
                    )
                    gamma_independent = pull_core_checkins(gamma_db, gateway_port)
                    delta_independent_after = pull_core_checkins(delta_db, gateway_port)
                    gamma_independent_final = pull_core_checkins(gamma_db, gateway_port)
                    independent_row = gamma_independent_final.get(independent_checkin_day, {})
                    if (
                        independent_row.get("mood") != 5
                        or independent_row.get("day_mode") != "low"
                        or independent_row.get("pending_sync")
                    ):
                        raise RuntimeError(
                            "real-core independent check-in content/mode writes conflicted or diverged: "
                            f"{gamma_independent!r} {delta_independent_after!r} {gamma_independent_final!r}"
                        )
                    independent_state = psql_scalar(
                        pg_port,
                        "select (select mood from public.portal_checkins "
                        f"where user_id = '{CORE_USER_ID}' and day = '{independent_checkin_day}') || '|' || "
                        "(select day_mode from public.portal_checkins "
                        f"where user_id = '{CORE_USER_ID}' and day = '{independent_checkin_day}')",
                    )
                    if independent_state != "5|low":
                        raise RuntimeError(
                            f"server independent check-in column-group state failed: {independent_state}"
                        )
                    print(
                        "wellness core independent check-in group probe: "
                        + json.dumps(
                            {
                                "day": independent_checkin_day,
                                "mood": 5,
                                "day_mode": "low",
                            },
                            sort_keys=True,
                        )
                        + f" state={independent_state}"
                    )

                    conflict_checkin_day = "2026-11-16"
                    conflict_created = run_core_example(
                        gamma_db, "checkin-add", gateway_port, conflict_checkin_day
                    )
                    if conflict_created.get("pending_after_sync"):
                        raise RuntimeError(
                            f"shared conflict check-in create failed: {conflict_created!r}"
                        )
                    pull_core_checkins(delta_db, gateway_port)
                    run_core_example(
                        gamma_db, "checkin-edit", gateway_port, conflict_checkin_day, "4"
                    )
                    run_core_example(
                        delta_db, "checkin-edit", gateway_port, conflict_checkin_day, "3"
                    )
                    gamma_checkin_after = pull_core_checkins(gamma_db, gateway_port)
                    delta_checkin_after = pull_core_checkins(delta_db, gateway_port)
                    gamma_checkin_final = pull_core_checkins(gamma_db, gateway_port)
                    gamma_checkin = gamma_checkin_final.get(conflict_checkin_day, {})
                    if (
                        gamma_checkin.get("mood") != 4
                        or gamma_checkin.get("pending_sync")
                    ):
                        raise RuntimeError(
                            "the first admitted same-row check-in edit did not remain authoritative: "
                            f"{gamma_checkin_after!r} {gamma_checkin_final!r}"
                        )
                    delta_checkin = delta_checkin_after.get(conflict_checkin_day, {})
                    if (
                        delta_checkin.get("mood") != 3
                        or not delta_checkin.get("pending_sync")
                        or delta_checkin.get("refused") != "sync_conflict"
                    ):
                        raise RuntimeError(
                            "the conflicting stale check-in edit was not preserved pending on its device: "
                            f"{delta_checkin_after!r}"
                        )
                    checkin_conflict_state = psql_scalar(
                        pg_port,
                        "select (select mood from public.portal_checkins "
                        f"where user_id = '{CORE_USER_ID}' and day = '{conflict_checkin_day}') || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and coll = 'portal_checkins' "
                        f"and row_id = '{conflict_checkin_day}')",
                    )
                    if checkin_conflict_state != "4|2":
                        raise RuntimeError(
                            "same-row stale check-in edit was not rejected as a conflict: "
                            f"{checkin_conflict_state}"
                        )
                    print(
                        "wellness core same-row check-in conflict probe: "
                        + json.dumps(
                            {
                                "day": conflict_checkin_day,
                                "authoritative_mood": 4,
                                "stale_edit_rejected": True,
                                "stale_refused_visible": True,
                            },
                            sort_keys=True,
                        )
                        + f" state={checkin_conflict_state}"
                    )

                    conflict_mode_day = "2026-11-17"
                    run_core_example(
                        gamma_db, "checkin-add", gateway_port, conflict_mode_day
                    )
                    run_core_example(
                        gamma_db, "mode-set", gateway_port, conflict_mode_day, "low"
                    )
                    gamma_mode_initial = pull_core_checkins(gamma_db, gateway_port)
                    if gamma_mode_initial.get(conflict_mode_day, {}).get("day_mode") != "low":
                        raise RuntimeError(
                            f"initial real-core day mode did not synchronize: {gamma_mode_initial!r}"
                        )
                    pull_core_checkins(delta_db, gateway_port)
                    run_core_example(
                        gamma_db, "mode-set", gateway_port, conflict_mode_day, "steady"
                    )
                    run_core_example(
                        delta_db, "mode-set", gateway_port, conflict_mode_day, "full"
                    )
                    gamma_mode_after = pull_core_checkins(gamma_db, gateway_port)
                    delta_mode_after = pull_core_checkins(delta_db, gateway_port)
                    gamma_mode_final = pull_core_checkins(gamma_db, gateway_port)
                    gamma_mode = gamma_mode_final.get(conflict_mode_day, {})
                    if gamma_mode.get("day_mode") != "steady" or gamma_mode.get("pending_sync"):
                        raise RuntimeError(
                            "the first admitted same-row day-mode edit did not remain authoritative: "
                            f"{gamma_mode_after!r} {gamma_mode_final!r}"
                        )
                    delta_mode = delta_mode_after.get(conflict_mode_day, {})
                    if (
                        delta_mode.get("day_mode") != "full"
                        or not delta_mode.get("pending_sync")
                        or delta_mode.get("mode_refused") != "sync_conflict"
                    ):
                        raise RuntimeError(
                            "the conflicting stale day-mode edit was not preserved pending with its transport state on its device: "
                            f"{delta_mode_after!r}"
                        )
                    if delta_mode.get("refused") is not None:
                        raise RuntimeError(
                            "an independent day-mode conflict was misreported as a check-in content refusal: "
                            f"{delta_mode_after!r}"
                        )
                    mode_conflict_state = psql_scalar(
                        pg_port,
                        "select (select day_mode from public.portal_checkins "
                        f"where user_id = '{CORE_USER_ID}' and day = '{conflict_mode_day}') || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and coll = 'portal_checkins' "
                        f"and row_id = '{conflict_mode_day}:mode')",
                    )
                    if mode_conflict_state != "steady|2":
                        raise RuntimeError(
                            "same-row stale day-mode edit was not rejected as a conflict: "
                            f"{mode_conflict_state}"
                        )
                    print(
                        "wellness core same-row day-mode conflict probe: "
                        + json.dumps(
                            {
                                "day": conflict_mode_day,
                                "authoritative_mode": "steady",
                                "stale_mode_rejected": True,
                                "stale_mode_refused_visible": True,
                            },
                            sort_keys=True,
                        )
                        + f" state={mode_conflict_state}"
                    )

                    use_server_content = run_core_example(
                        delta_db,
                        "checkin-use-server-content",
                        gateway_port,
                        conflict_checkin_day,
                    )
                    if (
                        use_server_content.get("mood") != 4
                        or use_server_content.get("pending_sync") is not False
                        or use_server_content.get("refused") is not None
                    ):
                        raise RuntimeError(
                            "check-in content use-server resolution did not accept the authoritative copy locally: "
                            f"{use_server_content!r}"
                        )
                    delta_content_resolution = pull_core_checkins(delta_db, gateway_port).get(
                        conflict_checkin_day, {}
                    )
                    content_use_server_state = psql_scalar(
                        pg_port,
                        "select (select mood from public.portal_checkins "
                        f"where user_id = '{CORE_USER_ID}' and day = '{conflict_checkin_day}') || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and coll = 'portal_checkins' "
                        f"and row_id = '{conflict_checkin_day}')",
                    )
                    if (
                        delta_content_resolution.get("mood") != 4
                        or delta_content_resolution.get("pending_sync")
                        or content_use_server_state != "4|2"
                    ):
                        raise RuntimeError(
                            "check-in content use-server resolution mutated the server or lost reconciliation: "
                            f"{delta_content_resolution!r} {content_use_server_state}"
                        )

                    keep_content_day = "2026-11-18"
                    run_core_example(gamma_db, "checkin-add", gateway_port, keep_content_day)
                    pull_core_checkins(delta_db, gateway_port)
                    run_core_example(gamma_db, "checkin-edit", gateway_port, keep_content_day, "5")
                    run_core_example(delta_db, "checkin-edit", gateway_port, keep_content_day, "1")
                    pull_core_checkins(gamma_db, gateway_port)
                    conflicted_keep_content = pull_core_checkins(delta_db, gateway_port).get(
                        keep_content_day, {}
                    )
                    if conflicted_keep_content.get("refused") != "sync_conflict":
                        raise RuntimeError(
                            f"keep-local content conflict setup failed: {conflicted_keep_content!r}"
                        )
                    keep_content = run_core_example(
                        delta_db,
                        "checkin-keep-local-content",
                        gateway_port,
                        keep_content_day,
                    )
                    if (
                        keep_content.get("mood") != 1
                        or keep_content.get("pending_sync") is not True
                        or keep_content.get("refused") is not None
                    ):
                        raise RuntimeError(
                            "check-in content keep-local resolution did not rebase the exact local version: "
                            f"{keep_content!r}"
                        )
                    delta_keep_content = pull_core_checkins(delta_db, gateway_port).get(
                        keep_content_day, {}
                    )
                    content_keep_local_state = psql_scalar(
                        pg_port,
                        "select (select mood from public.portal_checkins "
                        f"where user_id = '{CORE_USER_ID}' and day = '{keep_content_day}') || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and coll = 'portal_checkins' "
                        f"and row_id = '{keep_content_day}')",
                    )
                    if (
                        delta_keep_content.get("mood") != 1
                        or delta_keep_content.get("pending_sync")
                        or content_keep_local_state != "1|3"
                    ):
                        raise RuntimeError(
                            "check-in content keep-local resolution was not admitted over the authoritative base: "
                            f"{delta_keep_content!r} {content_keep_local_state}"
                        )

                    use_server_mode = run_core_example(
                        delta_db,
                        "checkin-use-server-mode",
                        gateway_port,
                        conflict_mode_day,
                    )
                    if (
                        use_server_mode.get("day_mode") != "steady"
                        or use_server_mode.get("pending_sync") is not False
                        or use_server_mode.get("mode_refused") is not None
                    ):
                        raise RuntimeError(
                            "day-mode use-server resolution did not accept the authoritative choice locally: "
                            f"{use_server_mode!r}"
                        )
                    delta_mode_resolution = pull_core_checkins(delta_db, gateway_port).get(
                        conflict_mode_day, {}
                    )
                    mode_use_server_state = psql_scalar(
                        pg_port,
                        "select (select day_mode from public.portal_checkins "
                        f"where user_id = '{CORE_USER_ID}' and day = '{conflict_mode_day}') || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and coll = 'portal_checkins' "
                        f"and row_id = '{conflict_mode_day}:mode')",
                    )
                    if (
                        delta_mode_resolution.get("day_mode") != "steady"
                        or delta_mode_resolution.get("pending_sync")
                        or mode_use_server_state != "steady|2"
                    ):
                        raise RuntimeError(
                            "day-mode use-server resolution mutated the server or lost reconciliation: "
                            f"{delta_mode_resolution!r} {mode_use_server_state}"
                        )

                    keep_mode_day = "2026-11-19"
                    run_core_example(gamma_db, "checkin-add", gateway_port, keep_mode_day)
                    run_core_example(gamma_db, "mode-set", gateway_port, keep_mode_day, "low")
                    pull_core_checkins(gamma_db, gateway_port)
                    pull_core_checkins(delta_db, gateway_port)
                    run_core_example(gamma_db, "mode-set", gateway_port, keep_mode_day, "steady")
                    run_core_example(delta_db, "mode-set", gateway_port, keep_mode_day, "full")
                    pull_core_checkins(gamma_db, gateway_port)
                    conflicted_keep_mode = pull_core_checkins(delta_db, gateway_port).get(
                        keep_mode_day, {}
                    )
                    if conflicted_keep_mode.get("mode_refused") != "sync_conflict":
                        raise RuntimeError(
                            f"keep-local day-mode conflict setup failed: {conflicted_keep_mode!r}"
                        )
                    keep_mode = run_core_example(
                        delta_db,
                        "checkin-keep-local-mode",
                        gateway_port,
                        keep_mode_day,
                    )
                    if (
                        keep_mode.get("day_mode") != "full"
                        or keep_mode.get("pending_sync") is not True
                        or keep_mode.get("mode_refused") is not None
                    ):
                        raise RuntimeError(
                            "day-mode keep-local resolution did not rebase the exact local choice: "
                            f"{keep_mode!r}"
                        )
                    delta_keep_mode = pull_core_checkins(delta_db, gateway_port).get(
                        keep_mode_day, {}
                    )
                    mode_keep_local_state = psql_scalar(
                        pg_port,
                        "select (select day_mode from public.portal_checkins "
                        f"where user_id = '{CORE_USER_ID}' and day = '{keep_mode_day}') || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and coll = 'portal_checkins' "
                        f"and row_id = '{keep_mode_day}:mode')",
                    )
                    if (
                        delta_keep_mode.get("day_mode") != "full"
                        or delta_keep_mode.get("pending_sync")
                        or mode_keep_local_state != "full|3"
                    ):
                        raise RuntimeError(
                            "day-mode keep-local resolution was not admitted over the authoritative base: "
                            f"{delta_keep_mode!r} {mode_keep_local_state}"
                        )

                    clear_mode_day = "2026-11-20"
                    run_core_example(gamma_db, "checkin-add", gateway_port, clear_mode_day)
                    run_core_example(gamma_db, "mode-set", gateway_port, clear_mode_day, "low")
                    pull_core_checkins(gamma_db, gateway_port)
                    pull_core_checkins(delta_db, gateway_port)
                    run_core_example(gamma_db, "mode-clear", gateway_port, clear_mode_day)
                    run_core_example(delta_db, "mode-set", gateway_port, clear_mode_day, "full")
                    pull_core_checkins(gamma_db, gateway_port)
                    conflicted_clear_mode = pull_core_checkins(delta_db, gateway_port).get(
                        clear_mode_day, {}
                    )
                    if conflicted_clear_mode.get("mode_refused") != "sync_conflict":
                        raise RuntimeError(
                            f"cleared day-mode conflict setup failed: {conflicted_clear_mode!r}"
                        )
                    clear_mode = run_core_example(
                        delta_db,
                        "checkin-use-server-mode",
                        gateway_port,
                        clear_mode_day,
                    )
                    if (
                        clear_mode.get("day_mode") is not None
                        or clear_mode.get("pending_sync") is not False
                        or clear_mode.get("mode_refused") is not None
                    ):
                        raise RuntimeError(
                            "day-mode use-server resolution did not accept an authoritative clear: "
                            f"{clear_mode!r}"
                        )
                    delta_clear_mode = pull_core_checkins(delta_db, gateway_port).get(
                        clear_mode_day, {}
                    )
                    clear_mode_state = psql_scalar(
                        pg_port,
                        "select coalesce((select day_mode from public.portal_checkins "
                        f"where user_id = '{CORE_USER_ID}' and day = '{clear_mode_day}'), '<none>') || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and coll = 'portal_checkins' "
                        f"and row_id = '{clear_mode_day}:mode')",
                    )
                    if (
                        delta_clear_mode.get("day_mode") is not None
                        or delta_clear_mode.get("pending_sync")
                        or clear_mode_state != "<none>|2"
                    ):
                        raise RuntimeError(
                            "authoritative cleared day mode was not preserved through reconciliation: "
                            f"{delta_clear_mode!r} {clear_mode_state}"
                        )

                    print(
                        "wellness core check-in conflict-resolution probe: "
                        + json.dumps(
                            {
                                "content_keep_local": True,
                                "content_keep_local_state": content_keep_local_state,
                                "content_use_server_state": content_use_server_state,
                                "content_use_server_without_network_mutation": True,
                                "mode_clear_state": clear_mode_state,
                                "mode_keep_local": True,
                                "mode_keep_local_state": mode_keep_local_state,
                                "mode_use_server_state": mode_use_server_state,
                                "mode_use_server_without_network_mutation": True,
                                "authoritative_mode_clear": True,
                            },
                            sort_keys=True,
                        )
                    )

                    absent_row_day = "2026-11-21"
                    run_core_example(gamma_db, "checkin-add", gateway_port, absent_row_day)
                    run_core_example(gamma_db, "mode-set", gateway_port, absent_row_day, "low")
                    pull_core_checkins(gamma_db, gateway_port)
                    pull_core_checkins(delta_db, gateway_port)
                    run_core_example(
                        gamma_db, "checkin-clear-content", gateway_port, absent_row_day
                    )
                    run_core_example(
                        delta_db, "checkin-edit", gateway_port, absent_row_day, "1"
                    )
                    pull_core_checkins(gamma_db, gateway_port)
                    gamma_absent_clear = run_core_example(
                        gamma_db, "checkin-get", gateway_port, absent_row_day
                    )
                    if (
                        gamma_absent_clear.get("mood") is not None
                        or gamma_absent_clear.get("pending_sync") is not False
                        or gamma_absent_clear.get("refused") is not None
                    ):
                        raise RuntimeError(
                            "authoritative content clear was not admitted cleanly: "
                            f"{gamma_absent_clear!r}"
                        )
                    pull_core_checkins(delta_db, gateway_port)
                    absent_initial = run_core_example(
                        delta_db, "checkin-get", gateway_port, absent_row_day
                    )
                    if absent_initial.get("refused") != "sync_conflict":
                        absent_content_revision = psql_scalar(
                            pg_port,
                            "select coalesce((select content_revision::text from public.portal_checkin_sync_states "
                            f"where user_id = '{CORE_USER_ID}' and day = '{absent_row_day}'), '<none>')",
                        )
                        absent_operation_count = psql_scalar(
                            pg_port,
                            "select count(*) from public.portal_member_sync_operations "
                            f"where user_id = '{CORE_USER_ID}' and coll = 'portal_checkins' "
                            f"and row_id = '{absent_row_day}'",
                        )
                        absent_mode_revision = psql_scalar(
                            pg_port,
                            "select coalesce((select mode_revision::text from public.portal_checkin_sync_states "
                            f"where user_id = '{CORE_USER_ID}' and day = '{absent_row_day}'), '<none>')",
                        )
                        absent_physical = psql_scalar(
                            pg_port,
                            "select coalesce((select coalesce(mood::text, '<null>') || '/' || "
                            "coalesce(day_mode, '<null>') from public.portal_checkins "
                            f"where user_id = '{CORE_USER_ID}' and day = '{absent_row_day}'), '<missing>')",
                        )
                        absent_mode_operations = psql_scalar(
                            pg_port,
                            "select count(*) from public.portal_member_sync_operations "
                            f"where user_id = '{CORE_USER_ID}' and coll = 'portal_checkins' "
                            f"and row_id = '{absent_row_day}:mode'",
                        )
                        raise RuntimeError(
                            "authoritative content clear did not conflict before row removal: "
                            f"{absent_initial!r} content_revision={absent_content_revision} "
                            f"content_operations={absent_operation_count} mode_revision={absent_mode_revision} "
                            f"mode_operations={absent_mode_operations} physical={absent_physical}"
                        )
                    run_core_example(gamma_db, "mode-clear", gateway_port, absent_row_day)
                    pull_core_checkins(gamma_db, gateway_port)
                    pull_core_checkins(delta_db, gateway_port)
                    absent_before = run_core_example(
                        delta_db, "checkin-get", gateway_port, absent_row_day
                    )
                    if (
                        absent_before.get("refused") != "sync_conflict"
                        or absent_before.get("mode_refused") is not None
                        or absent_before.get("day_mode") is not None
                        or absent_before.get("mood") != 1
                    ):
                        raise RuntimeError(
                            "authoritative absent-row conflict setup did not preserve independent state: "
                            f"{absent_before!r}"
                        )
                    absent_content = run_core_example(
                        delta_db,
                        "checkin-use-server-content",
                        gateway_port,
                        absent_row_day,
                    )
                    absent_row_state = psql_scalar(
                        pg_port,
                        "select coalesce((select mood from public.portal_checkins "
                        f"where user_id = '{CORE_USER_ID}' and day = '{absent_row_day}')::text, '<none>') || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and coll = 'portal_checkins' "
                        f"and row_id = '{absent_row_day}')",
                    )
                    absent_mode_state = psql_scalar(
                        pg_port,
                        "select coalesce((select day_mode from public.portal_checkins "
                        f"where user_id = '{CORE_USER_ID}' and day = '{absent_row_day}'), '<none>') || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and coll = 'portal_checkins' "
                        f"and row_id = '{absent_row_day}:mode')",
                    )
                    if (
                        absent_content.get("visible") is not False
                        or absent_row_state != "<none>|2"
                        or absent_mode_state != "<none>|2"
                    ):
                        raise RuntimeError(
                            "authoritative absent-row content clear was not accepted exactly: "
                            f"{absent_content!r} {absent_row_state} {absent_mode_state}"
                        )
                    print(
                        "wellness core absent-row check-in conflict-resolution probe: "
                        + json.dumps(
                            {
                                "clean_mode_cleared": True,
                                "content_state": absent_row_state,
                                "day": absent_row_day,
                                "mode_state": absent_mode_state,
                                "use_server_content_clear": True,
                                "use_server_without_network_mutation": True,
                            },
                            sort_keys=True,
                        )
                    )

                    old_resolution_day = "2025-01-01"
                    run_core_example(gamma_db, "checkin-add", gateway_port, old_resolution_day)
                    run_core_example(gamma_db, "mode-set", gateway_port, old_resolution_day, "low")
                    pull_core_checkins(gamma_db, gateway_port)
                    pull_core_checkins(delta_db, gateway_port)
                    run_core_example(
                        gamma_db, "checkin-edit", gateway_port, old_resolution_day, "5"
                    )
                    run_core_example(gamma_db, "mode-clear", gateway_port, old_resolution_day)
                    run_core_example(
                        delta_db, "checkin-edit", gateway_port, old_resolution_day, "1"
                    )
                    run_core_example(delta_db, "mode-set", gateway_port, old_resolution_day, "full")
                    pull_core_checkins(gamma_db, gateway_port)
                    psql(
                        pg_port,
                        "-c",
                        "insert into public.portal_checkins (user_id, day, mood, mira_reads) "
                        f"select '{CORE_USER_ID}', date '2027-01-01' + g, 3, true "
                        "from generate_series(0, 89) g;",
                    )
                    pull_core_checkins(delta_db, gateway_port)
                    conflicted_old = run_core_example(
                        delta_db, "checkin-get", gateway_port, old_resolution_day
                    )
                    if (
                        conflicted_old.get("refused") != "sync_conflict"
                        or conflicted_old.get("mode_refused") != "sync_conflict"
                    ):
                        raise RuntimeError(
                            f"out-of-window check-in conflict setup failed: {conflicted_old!r}"
                        )
                    old_content = run_core_example(
                        delta_db,
                        "checkin-use-server-content",
                        gateway_port,
                        old_resolution_day,
                    )
                    old_mode = run_core_example(
                        delta_db,
                        "checkin-use-server-mode",
                        gateway_port,
                        old_resolution_day,
                    )
                    pull_core_checkins(delta_db, gateway_port)
                    old_after = run_core_example(
                        delta_db, "checkin-get", gateway_port, old_resolution_day
                    )
                    old_retention_pruned = not old_after.get("visible")
                    old_content_state = psql_scalar(
                        pg_port,
                        "select (select mood from public.portal_checkins "
                        f"where user_id = '{CORE_USER_ID}' and day = '{old_resolution_day}') || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and coll = 'portal_checkins' "
                        f"and row_id = '{old_resolution_day}')",
                    )
                    old_mode_state = psql_scalar(
                        pg_port,
                        "select coalesce((select day_mode from public.portal_checkins "
                        f"where user_id = '{CORE_USER_ID}' and day = '{old_resolution_day}'), '<none>') || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and coll = 'portal_checkins' "
                        f"and row_id = '{old_resolution_day}:mode')",
                    )
                    if (
                        old_content.get("mood") != 5
                        or old_mode.get("day_mode") is not None
                        or old_mode.get("pending_sync") is not False
                        or not old_retention_pruned
                        or old_content_state != "5|2"
                        or old_mode_state != "<none>|2"
                    ):
                        raise RuntimeError(
                            "out-of-window check-in resolution evidence diverged: "
                            f"{old_content!r} {old_mode!r} {old_after!r} "
                            f"{old_content_state} {old_mode_state}"
                        )
                    print(
                        "wellness core out-of-window check-in conflict-resolution probe: "
                        + json.dumps(
                            {
                                "day": old_resolution_day,
                                "content_state": old_content_state,
                                "mode_state": old_mode_state,
                                "outside_recent_window": True,
                                "use_server_content": True,
                                "use_server_cleared_mode": True,
                                "ordinary_retention_not_widened": old_retention_pruned,
                            },
                            sort_keys=True,
                        )
                    )

                    pull_core_journey(gamma_db, gateway_port)
                    pull_core_journey(delta_db, gateway_port)
                    run_core_example(
                        gamma_db, "journey-sync-set", gateway_port, "mood_chart", "false"
                    )
                    run_core_example(
                        gamma_db, "journey-sync-set", gateway_port, "mood_chart", "true"
                    )
                    delta_journey_base = pull_core_journey(delta_db, gateway_port)
                    if delta_journey_base.get("mood_chart") is not True:
                        raise RuntimeError(
                            "initial real-core journey consent did not synchronize: "
                            f"{delta_journey_base!r}"
                        )
                    run_core_example(
                        gamma_db, "journey-sync-set", gateway_port, "mood_chart", "false"
                    )
                    run_core_example(
                        gamma_db, "journey-sync-set", gateway_port, "mood_chart", "true"
                    )
                    run_core_example(
                        delta_db, "journey-set", gateway_port, "mood_chart", "false"
                    )
                    run_core_example(
                        delta_db, "journey-set", gateway_port, "journal", "false"
                    )
                    gamma_journey_after = pull_core_journey(gamma_db, gateway_port)
                    delta_journey_after = pull_core_journey(delta_db, gateway_port)
                    gamma_journey_final = pull_core_journey(gamma_db, gateway_port)
                    if gamma_journey_final.get("mood_chart") is not True:
                        raise RuntimeError(
                            "the first admitted journey consent sequence did not remain authoritative: "
                            f"{gamma_journey_after!r} {gamma_journey_final!r}"
                        )
                    if delta_journey_after.get("mood_chart") is not False:
                        raise RuntimeError(
                            "the conflicting stale journey consent choice was not preserved on its device: "
                            f"{delta_journey_after!r}"
                        )
                    if delta_journey_after.get("journal") is not False:
                        raise RuntimeError(
                            "the independent real-core journal consent choice did not synchronize: "
                            f"{delta_journey_after!r}"
                        )
                    journey_conflict_state = psql_scalar(
                        pg_port,
                        "select (select journey_mood_chart::int from public.portal_members "
                        f"where user_id = '{CORE_USER_ID}') || '|' || "
                        "(select journey_journal::int from public.portal_members "
                        f"where user_id = '{CORE_USER_ID}') || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and row_id = 'journey:mood_chart') || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and row_id = 'journey:journal')",
                    )
                    if journey_conflict_state != "1|0|4|1":
                        raise RuntimeError(
                            "same-row stale journey consent edit was not rejected as a conflict: "
                            f"{journey_conflict_state}"
                        )
                    print(
                        "wellness core journey consent conflict probe: "
                        + json.dumps(
                            {
                                "authoritative_mood_chart": True,
                                "independent_journal": False,
                                "stale_close_rejected": True,
                            },
                            sort_keys=True,
                        )
                        + f" state={journey_conflict_state}"
                    )

                    visible_journey = run_core_example(
                        delta_db, "journey-sync-error", gateway_port, "mood_chart"
                    )
                    if visible_journey.get("sync_error") != "sync_conflict":
                        raise RuntimeError(
                            "journey consent conflict visibility was not exposed by the real core: "
                            f"{visible_journey!r}"
                        )
                    clean_journey = run_core_example(
                        delta_db, "journey-sync-error", gateway_port, "journal"
                    )
                    if clean_journey.get("sync_error") is not None:
                        raise RuntimeError(
                            "an independently admitted journey consent choice was misreported as conflicted: "
                            f"{clean_journey!r}"
                        )
                    print(
                        "wellness core journey consent conflict-visibility probe: "
                        + json.dumps(
                            {
                                "part": "mood_chart",
                                "sync_error": "sync_conflict",
                                "independent_journal_clean": True,
                            },
                            sort_keys=True,
                        )
                        + f" state={journey_conflict_state}"
                    )

                    use_journey = run_core_example(
                        delta_db, "journey-use-server", gateway_port, "mood_chart"
                    )
                    if use_journey.get("allowed") is not True:
                        raise RuntimeError(
                            "journey use-server reconciliation did not accept the authoritative choice: "
                            f"{use_journey!r}"
                        )
                    pull_core_journey(delta_db, gateway_port)

                    run_core_example(
                        gamma_db, "journey-sync-set", gateway_port, "milestones", "false"
                    )
                    run_core_example(
                        gamma_db, "journey-sync-set", gateway_port, "milestones", "true"
                    )
                    pull_core_journey(delta_db, gateway_port)
                    run_core_example(
                        gamma_db, "journey-sync-set", gateway_port, "milestones", "false"
                    )
                    run_core_example(
                        gamma_db, "journey-sync-set", gateway_port, "milestones", "true"
                    )
                    run_core_example(
                        delta_db, "journey-set", gateway_port, "milestones", "false"
                    )
                    pull_core_journey(delta_db, gateway_port)
                    keep_journey = run_core_example(
                        delta_db, "journey-keep-local", gateway_port, "milestones"
                    )
                    if keep_journey.get("allowed") is not False:
                        raise RuntimeError(
                            "journey keep-local reconciliation did not preserve the local choice: "
                            f"{keep_journey!r}"
                        )
                    pull_core_journey(delta_db, gateway_port)
                    journey_resolution_state = psql_scalar(
                        pg_port,
                        "select (select journey_mood_chart::int from public.portal_members "
                        f"where user_id = '{CORE_USER_ID}') || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and row_id = 'journey:mood_chart') || '|' || "
                        "(select journey_milestones::int from public.portal_members "
                        f"where user_id = '{CORE_USER_ID}') || '|' || "
                        "(select count(*) from public.portal_member_sync_operations "
                        f"where user_id = '{CORE_USER_ID}' and row_id = 'journey:milestones')",
                    )
                    if journey_resolution_state != "1|4|0|5":
                        raise RuntimeError(
                            "journey conflict-resolution reconciliation failed: "
                            f"{journey_resolution_state}"
                        )
                    print(
                        "wellness core journey consent conflict-resolution probe: "
                        + json.dumps(
                            {
                                "keep_local_allowed": False,
                                "keep_local_part": "milestones",
                                "use_server_allowed": True,
                                "use_server_part": "mood_chart",
                                "use_server_without_network_mutation": True,
                            },
                            sort_keys=True,
                        )
                        + f" state={journey_resolution_state}"
                    )
                    capped_habit_created = run_core_example(
                        gamma_db, "habit-add", gateway_port, "capped conflict habit"
                    )
                    capped_habit_id = capped_habit_created.get("habit_id")
                    if not capped_habit_id or capped_habit_created.get("pending_after_sync"):
                        raise RuntimeError(
                            f"capped habit conflict setup create failed: {capped_habit_created!r}"
                        )
                    pull_core_habits(delta_db, gateway_port)
                    run_core_example(
                        gamma_db, "habit-small", gateway_port, capped_habit_id, "gamma capped small"
                    )
                    run_core_example(
                        delta_db, "habit-small", gateway_port, capped_habit_id, "delta capped small"
                    )
                    pull_core_habits(gamma_db, gateway_port)

                    # The server's ordinary collection page is bounded at 1,000 rows.
                    # These synthetic rows sort before the conflicted row, so the ordinary
                    # collection response omits that row even though it exists.
                    psql(pg_port, "-c", f"""
insert into public.portal_habits (id, user_id, name, sort_order, created_at)
select gen_random_uuid(), '{CORE_USER_ID}', 'ordinary-page filler ' || g,
       -1000 + g, '2026-01-01T00:00:00Z'::timestamptz + g * interval '1 microsecond'
from generate_series(0, 999) as g;
""")
                    ordinary_status, ordinary_rows = rest_write(
                        rest_port,
                        jwt(CORE_USER_ID, int(time.time()) + 3600, CORE_EMAIL),
                        "GET",
                        "portal_habits?select=id,name,small_version,sort_order,created_at,archived_at,sync_revision&order=sort_order,created_at",
                    )
                    if (
                        ordinary_status != 200
                        or not isinstance(ordinary_rows, list)
                        or len(ordinary_rows) != 1000
                        or any(row.get("id") == capped_habit_id for row in ordinary_rows)
                    ):
                        raise RuntimeError(
                            "the capped ordinary habit collection fixture did not omit the conflicted row: "
                            f"status={ordinary_status} rows={len(ordinary_rows or [])} target={capped_habit_id}"
                        )

                    capped_conflict_rows = pull_core_habits(delta_db, gateway_port)
                    if capped_conflict_rows.get(capped_habit_id, {}).get("habit_sync_error") != "sync_conflict":
                        raise RuntimeError(
                            "capped habit conflict staging failed: "
                            f"{capped_conflict_rows!r}"
                        )
                    capped_use_before = int(
                        psql_scalar(pg_port, habit_receipt_count_sql(CORE_USER_ID, capped_habit_id))
                    )
                    capped_use_resolution = run_core_example(
                        delta_db, "habit-use-server", gateway_port, capped_habit_id
                    )
                    capped_use_after = int(
                        psql_scalar(pg_port, habit_receipt_count_sql(CORE_USER_ID, capped_habit_id))
                    )
                    if (
                        capped_use_resolution.get("visible") is not True
                        or capped_use_resolution.get("small_version") != "gamma capped small"
                        or capped_use_resolution.get("pending_sync") is not False
                        or capped_use_resolution.get("habit_pending_sync") is not False
                        or capped_use_resolution.get("habit_sync_error") is not None
                        or capped_use_after != capped_use_before
                    ):
                        raise RuntimeError(
                            "habit use-server reconciliation did not use exact targeted evidence "
                            "when the ordinary collection omitted the row: "
                            f"{capped_use_resolution!r} before={capped_use_before} after={capped_use_after}"
                        )
                    print(
                        "wellness core habit targeted-resolution probe: "
                        + json.dumps(
                            {
                                "habit_id": capped_habit_id,
                                "ordinary_collection_rows": len(ordinary_rows),
                                "ordinary_first_page_omitted": True,
                                "use_server_new_operations": capped_use_after - capped_use_before,
                            },
                            sort_keys=True,
                        )
                    )

                    # Once the conflict is resolved the row is an ordinary clean
                    # cache row, so targeted conflict evidence no longer protects
                    # it. A second pull over the same capped collection must keep
                    # both it and every filler row: omission here is cache loss,
                    # not server deletion.
                    paged_habit_rows = pull_core_habits(delta_db, gateway_port)
                    filler_habit_rows = sum(
                        1
                        for row in paged_habit_rows.values()
                        if row.get("name", "").startswith("ordinary-page filler ")
                    )
                    if capped_habit_id not in paged_habit_rows or filler_habit_rows != 1000:
                        raise RuntimeError(
                            "a capped ordinary habit collection replaced the cache with an incomplete page: "
                            f"target_present={capped_habit_id in paged_habit_rows} "
                            f"filler_rows={filler_habit_rows}"
                        )

                    # The same replacement rule governs the other member-row
                    # collections. Stage one clean row at the end of each keyset
                    # ordering, cache it before the collection overflows one
                    # PostgREST page, then insert 1,000 rows sorted before it.
                    page_habit_id = "ffffffff-ffff-ffff-ffff-ffffffffff01"
                    page_journal_id = "ffffffff-ffff-ffff-ffff-ffffffffff02"
                    page_record_id = "ffffffff-ffff-ffff-ffff-ffffffffff03"
                    page_guide_id = "ffffffff-ffff-ffff-ffff-ffffffffff04"
                    page_tick_day = time.strftime("%Y-%m-%d", time.gmtime())
                    psql(pg_port, "-c", f"""
set request.jwt.claim.sub = '{CORE_USER_ID}';
insert into public.portal_habits
  (id, user_id, name, sort_order, created_at, sync_revision)
values
  ('{page_habit_id}', '{CORE_USER_ID}', 'paged habit target', 9999,
   '2026-01-02T00:00:00Z'::timestamptz, 1);
insert into public.portal_habit_log_states
  (habit_id, user_id, day, present, updated_at, sync_revision)
values
  ('{page_habit_id}', '{CORE_USER_ID}', '{page_tick_day}'::date, true, now(), 1);
insert into public.portal_journal_entries
  (id, user_id, body, created_at, updated_at, local_day, sync_revision)
values
  ('{page_journal_id}', '{CORE_USER_ID}', 'paged journal target',
   '2026-01-02T00:00:00Z'::timestamptz, '2026-01-02T00:00:00Z'::timestamptz,
   '2026-01-02'::date, 1);
insert into public.portal_health_items
  (id, user_id, kind, title, detail, occurred_on, mira_shared, created_at, sync_revision)
values
  ('{page_record_id}', '{CORE_USER_ID}', 'event', 'paged record target', null,
   '2026-01-02'::date, false, '2026-01-02T00:00:00Z'::timestamptz, 1);
insert into public.portal_guide_lines
  (id, user_id, section, kind, body, mode, sort_order, source, affirmed_at,
   created_at, updated_at, archived_at, link_type, link_ref, pair_id,
   provider_include, sync_revision)
values
  ('{page_guide_id}', '{CORE_USER_ID}', 's1', 'note', 'paged guide target', null,
   9999, 'member', '2026-01-02T00:00:00Z'::timestamptz,
   '2026-01-02T00:00:00Z'::timestamptz, '2026-01-02T00:00:00Z'::timestamptz,
   null, null, null, null, false, 1);
""")
                    (
                        initial_page_entries,
                        initial_page_records,
                        initial_page_habits,
                        initial_page_guide,
                        _initial_page_shared,
                        _initial_page_checkins,
                        _initial_page_journey,
                    ) = pull_core_result(delta_db, gateway_port)
                    if (
                        page_journal_id not in initial_page_entries
                        or page_record_id not in initial_page_records
                        or page_habit_id not in initial_page_habits
                        or page_guide_id not in initial_page_guide
                        or initial_page_habits.get(page_habit_id, {}).get("done") is not True
                    ):
                        raise RuntimeError(
                            "clean pagination target fixture did not cache before the overflow: "
                            f"journal={page_journal_id in initial_page_entries} "
                            f"record={page_record_id in initial_page_records} "
                            f"habit={page_habit_id in initial_page_habits} "
                            f"guide={page_guide_id in initial_page_guide} "
                            f"tick={initial_page_habits.get(page_habit_id, {})!r}"
                        )

                    journal_prefix = "e1000000"
                    record_prefix = "e2000000"
                    guide_prefix = "e3000000"
                    psql(pg_port, "-c", f"""
set request.jwt.claim.sub = '{CORE_USER_ID}';
insert into public.portal_journal_entries
  (id, user_id, body, created_at, updated_at, local_day, sync_revision)
select ('{journal_prefix}-0000-4000-8000-' || lpad(to_hex(g), 12, '0'))::uuid,
       '{CORE_USER_ID}', 'paged journal filler ' || g,
       '2026-06-01T00:00:00Z'::timestamptz + g * interval '1 microsecond',
       '2026-06-01T00:00:00Z'::timestamptz + g * interval '1 microsecond',
       '2026-06-01'::date, 1
from generate_series(0, 999) as g;
insert into public.portal_health_items
  (id, user_id, kind, title, detail, occurred_on, mira_shared, created_at, sync_revision)
select ('{record_prefix}-0000-4000-8000-' || lpad(to_hex(g), 12, '0'))::uuid,
       '{CORE_USER_ID}', 'event', 'paged record filler ' || g, null,
       '2026-06-01'::date, false,
       '2026-06-01T00:00:00Z'::timestamptz + g * interval '1 microsecond', 1
from generate_series(0, 999) as g;
insert into public.portal_guide_lines
  (id, user_id, section, kind, body, mode, sort_order, source, affirmed_at,
   created_at, updated_at, archived_at, link_type, link_ref, pair_id,
   provider_include, sync_revision)
select ('{guide_prefix}-0000-4000-8000-' || lpad(to_hex(g), 12, '0'))::uuid,
       '{CORE_USER_ID}', 's1', 'note', 'paged guide filler ' || g, null,
       -1000 + g, 'member',
       '2026-06-01T00:00:00Z'::timestamptz + g * interval '1 microsecond',
       '2026-06-01T00:00:00Z'::timestamptz + g * interval '1 microsecond',
       '2026-06-01T00:00:00Z'::timestamptz + g * interval '1 microsecond',
       null, null, null, null, false, 1
from generate_series(0, 999) as g;
insert into public.portal_habit_log_states
  (habit_id, user_id, day, present, updated_at, sync_revision)
select id, user_id, '{page_tick_day}'::date, true, now(), 1
from public.portal_habits
where user_id = '{CORE_USER_ID}' and name like 'ordinary-page filler %';
""")

                    first_page_checks = [
                        (
                            "journal",
                            "portal_journal_entries?select=id&order=id.asc",
                            page_journal_id,
                        ),
                        (
                            "record",
                            "portal_health_items?select=id&order=id.asc",
                            page_record_id,
                        ),
                        (
                            "guide",
                            "portal_guide_lines?select=id&archived_at=is.null&order=id.asc",
                            page_guide_id,
                        ),
                        (
                            "habit",
                            "portal_habits?select=id&order=id.asc",
                            page_habit_id,
                        ),
                        (
                            "habit_tick",
                            "portal_habit_log_states?select=habit_id,day"
                            f"&day=gte.{page_tick_day}&order=habit_id.asc,day.asc",
                            page_habit_id,
                        ),
                    ]
                    for label, query, target_id in first_page_checks:
                        page_status, page_rows = rest_write(
                            rest_port,
                            jwt(CORE_USER_ID, int(time.time()) + 3600, CORE_EMAIL),
                            "GET",
                            query,
                        )
                        key = "habit_id" if label == "habit_tick" else "id"
                        if (
                            page_status != 200
                            or not isinstance(page_rows, list)
                            or len(page_rows) != 1000
                            or any(row.get(key) == target_id for row in page_rows)
                        ):
                            raise RuntimeError(
                                f"the capped {label} first-page fixture did not omit its target: "
                                f"status={page_status} rows={len(page_rows or [])} target={target_id}"
                            )

                    (
                        paged_entries,
                        paged_records,
                        paged_habits,
                        paged_guide,
                        _paged_shared,
                        _paged_checkins,
                        _paged_journey,
                    ) = pull_core_result(delta_db, gateway_port)
                    filler_journal_ids = {
                        page_filler_uuid(journal_prefix, index) for index in range(1000)
                    }
                    filler_record_ids = {
                        page_filler_uuid(record_prefix, index) for index in range(1000)
                    }
                    filler_guide_ids = {
                        page_filler_uuid(guide_prefix, index) for index in range(1000)
                    }
                    paged_journal_count = len(filler_journal_ids & set(paged_entries))
                    paged_record_count = len(filler_record_ids & set(paged_records))
                    paged_guide_count = len(filler_guide_ids & set(paged_guide))
                    paged_habit_count = sum(
                        1
                        for row in paged_habits.values()
                        if row.get("name", "").startswith("ordinary-page filler ")
                    )
                    paged_tick_count = sum(
                        1
                        for row in paged_habits.values()
                        if row.get("name", "").startswith("ordinary-page filler ")
                        and row.get("done") is True
                    )
                    if (
                        page_journal_id not in paged_entries
                        or page_record_id not in paged_records
                        or page_habit_id not in paged_habits
                        or page_guide_id not in paged_guide
                        or paged_habits.get(page_habit_id, {}).get("done") is not True
                        or paged_journal_count != 1000
                        or paged_record_count != 1000
                        or paged_guide_count != 1000
                        or paged_habit_count != 1000
                        or paged_tick_count != 1000
                    ):
                        raise RuntimeError(
                            "complete member-row collection paging did not preserve every cached row: "
                            f"targets={[page_journal_id in paged_entries, page_record_id in paged_records, page_habit_id in paged_habits, page_guide_id in paged_guide]!r} "
                            f"target_tick={paged_habits.get(page_habit_id, {})!r} "
                            f"counts={paged_journal_count}/{paged_record_count}/{paged_guide_count}/{paged_habit_count}/{paged_tick_count}"
                        )
                    print(
                        "wellness core collection-pagination probe: "
                        + json.dumps(
                            {
                                "guide_filler_rows": paged_guide_count,
                                "guide_target_present": True,
                                "habit_filler_rows": paged_habit_count,
                                "habit_target_present": True,
                                "journal_filler_rows": paged_journal_count,
                                "journal_target_present": True,
                                "ordinary_first_page_rows": 1000,
                                "record_filler_rows": paged_record_count,
                                "record_target_present": True,
                                "tick_filler_rows": paged_tick_count,
                                "tick_target_present": True,
                            },
                            sort_keys=True,
                        )
                    )

                    path_enrollment_target = "ffffffff-0000-4000-8000-0000000000f1"
                    path_for_paging = psql_scalar(
                        pg_port,
                        "select id from public.portal_paths order by slug limit 1",
                    )
                    enrollment_filler_values = []
                    for index in range(1000):
                        enrollment_id = page_filler_uuid("20000000", index)
                        enrollment_filler_values.append(
                            f"('{enrollment_id}', '{CORE_USER_ID}', '{path_for_paging}', 'finished', '{{}}', "
                            f"'2021-01-01T00:00:00+00:00'::timestamptz + interval '{index} minute')"
                        )
                    for start in range(0, len(enrollment_filler_values), 100):
                        psql(
                            pg_port,
                            "-c",
                            "insert into public.portal_path_enrollments "
                            "(id, user_id, path_id, status, done_positions, started_at) values\n"
                            + ",\n".join(enrollment_filler_values[start:start + 100]),
                        )
                    psql(
                        pg_port,
                        "-c",
                        "insert into public.portal_path_enrollments "
                        "(id, user_id, path_id, status, done_positions, started_at) values "
                        f"('{path_enrollment_target}', '{CORE_USER_ID}', '{path_for_paging}', 'finished', '{{}}', "
                        "'2020-01-01T00:00:00+00:00')",
                    )
                    enrollment_page_status, enrollment_first_page = rest_write(
                        rest_port,
                        jwt(CORE_USER_ID, int(time.time()) + 3600, CORE_EMAIL),
                        "GET",
                        "portal_path_enrollments?select=id,path_id,status,done_positions,started_at,finished_at&order=started_at.desc",
                    )
                    if (
                        enrollment_page_status != 200
                        or not isinstance(enrollment_first_page, list)
                        or len(enrollment_first_page) != 1000
                        or any(row.get("id") == path_enrollment_target for row in enrollment_first_page)
                    ):
                        raise RuntimeError(
                            "the capped path-enrolment first-page fixture did not omit its target: "
                            f"status={enrollment_page_status} rows={len(enrollment_first_page or [])}"
                        )
                    enrollment_probe = run_core_example(
                        Path(core_dir) / "path-enrollment-device.db",
                        "paths",
                        gateway_port,
                        path_enrollment_target,
                    )
                    if (
                        enrollment_probe.get("enrollment_rows") != 1001
                        or enrollment_probe.get("target_position") != 1000
                        or enrollment_probe.get("target_present") is not True
                    ):
                        raise RuntimeError(
                            "complete path-enrolment paging omitted server-held history: "
                            f"{enrollment_probe!r}"
                        )
                    print(
                        "wellness core path-enrolment pagination probe: "
                        + json.dumps(
                            {
                                "enrollment_rows": enrollment_probe.get("enrollment_rows"),
                                "ordinary_first_page_rows": len(enrollment_first_page),
                                "target_position": enrollment_probe.get("target_position"),
                                "target_present": enrollment_probe.get("target_present"),
                            },
                            sort_keys=True,
                        )
                    )

                    active_paths = psql_scalar(
                        pg_port,
                        "select string_agg(id::text, ',' order by slug) "
                        "from (select id, slug from public.portal_paths order by slug limit 2) p",
                    ).split(",")
                    if len(active_paths) != 2 or active_paths[0] == active_paths[1]:
                        raise RuntimeError(f"active-path fixture paths unavailable: {active_paths!r}")
                    active_path_a, active_path_b = active_paths
                    active_path_token = jwt(CORE_USER_ID, int(time.time()) + 3600, CORE_EMAIL)

                    def start_active_path(path_id: str):
                        return rest_write(
                            rest_port,
                            active_path_token,
                            "POST",
                            "portal_path_enrollments?select=id",
                            {"path_id": path_id},
                            prefer="return=representation",
                        )

                    def active_path_state() -> str:
                        return psql_scalar(
                            pg_port,
                            "select count(*) || '|' || coalesce(string_agg(distinct path_id::text, ',' order by path_id::text), '') "
                            f"from public.portal_path_enrollments where user_id = '{CORE_USER_ID}' and status = 'active'",
                        )

                    first_active = start_active_path(active_path_a)
                    second_active = start_active_path(active_path_b)
                    sequential_active_state = active_path_state()
                    if first_active[0] not in (200, 201):
                        raise RuntimeError(f"active-path fixture first enrollment failed: {first_active!r}")
                    if second_active[0] in (200, 201) or sequential_active_state.split("|")[0] != "1":
                        raise RuntimeError(
                            "two different active paths were admitted for one member: "
                            f"first_status={first_active[0]} second_status={second_active[0]} "
                            f"active_state={sequential_active_state}"
                        )
                    if second_active[0] != 409 or second_active[1].get("code") != "23505":
                        raise RuntimeError(
                            "second active path refusal was not the server constraint: "
                            f"{second_active!r}"
                        )

                    psql(pg_port, "-c", f"delete from public.portal_path_enrollments where user_id = '{CORE_USER_ID}';")
                    raced_active_a, raced_active_b = race_actions(
                        lambda: start_active_path(active_path_a),
                        lambda: start_active_path(active_path_b),
                    )
                    active_outcomes = [raced_active_a, raced_active_b]
                    accepted_active = [outcome for outcome in active_outcomes if outcome[0] in (200, 201)]
                    refused_active = [outcome for outcome in active_outcomes if outcome[0] == 409]
                    race_active_state = active_path_state()
                    if (
                        len(accepted_active) != 1
                        or len(refused_active) != 1
                        or refused_active[0][1].get("code") != "23505"
                        or race_active_state.split("|")[0] != "1"
                    ):
                        raise RuntimeError(
                            "concurrent active-path admission diverged: "
                            f"outcomes={active_outcomes!r} active_state={race_active_state}"
                        )

                    active_winner_id = accepted_active[0][1][0]["id"]
                    dropped_active = rest_write(
                        rest_port,
                        active_path_token,
                        "PATCH",
                        f"portal_path_enrollments?id=eq.{active_winner_id}",
                        {"status": "dropped"},
                        prefer="return=minimal",
                    )
                    restarted_active = start_active_path(active_path_a)
                    final_active_state = psql_scalar(
                        pg_port,
                        "select (select count(*) from public.portal_path_enrollments "
                        f"where user_id = '{CORE_USER_ID}' and status = 'dropped') || '|' || "
                        "(select count(*) from public.portal_path_enrollments "
                        f"where user_id = '{CORE_USER_ID}' and status = 'active')",
                    )
                    if (
                        dropped_active[0] not in (200, 204)
                        or restarted_active[0] not in (200, 201)
                        or final_active_state != "1|1"
                    ):
                        raise RuntimeError(
                            "dropped active-path lifecycle diverged: "
                            f"dropped={dropped_active!r} restarted={restarted_active!r} final_state={final_active_state}"
                        )
                    print(
                        "wellness active-path server-authority probe: "
                        + json.dumps(
                            {
                                "concurrent_accepted": 1,
                                "dropped_then_restarted": True,
                                "exactly_one_active_after_race": True,
                                "second_active_refused": True,
                                "sequential_active_rows": 1,
                            },
                            sort_keys=True,
                        )
                    )

                    path_step_enrollment = restarted_active[1][0]["id"]
                    CoreGateway.path_step_write_barrier = True
                    CoreGateway.path_step_write_arrived = 0
                    locker = open_row_locker(pg_port, "portal_path_enrollments", path_step_enrollment)
                    blocked_before_release = False
                    try:
                        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
                            step_one = pool.submit(
                                run_core_example,
                                Path(core_dir) / "path-step-one-device.db",
                                "path-step-write",
                                gateway_port,
                                path_step_enrollment,
                                "1",
                            )
                            step_two = pool.submit(
                                run_core_example,
                                Path(core_dir) / "path-step-two-device.db",
                                "path-step-write",
                                gateway_port,
                                path_step_enrollment,
                                "2",
                            )
                            blocked_before_release = wait_for_two_blocked_path_writes(pg_port)
                            close_row_locker(locker)
                            step_results = [step_one.result(), step_two.result()]
                    finally:
                        if locker.poll() is None:
                            close_row_locker(locker)
                        CoreGateway.path_step_write_barrier = False
                        CoreGateway.path_step_write_arrived = 0
                    if any(result.get("write_ok") is not True for result in step_results):
                        raise RuntimeError(f"concurrent path-step writes failed: {step_results!r}")
                    path_step_state = psql_scalar(
                        pg_port,
                        "select coalesce(array_to_string(done_positions, ','), '') || '|' || status "
                        f"from public.portal_path_enrollments where id = '{path_step_enrollment}'",
                    )
                    if not blocked_before_release:
                        raise RuntimeError("path-step race fixture did not block both writes before release")
                    if path_step_state != "1,2|active":
                        raise RuntimeError(
                            "concurrent path-step writes lost one server transition: "
                            f"state={path_step_state!r} results={step_results!r}"
                        )
                    uncheck_step = rpc(
                        rest_port,
                        active_path_token,
                        "portal_path_step_write",
                        {
                            "p_enrollment_id": path_step_enrollment,
                            "p_position": 2,
                            "p_done": False,
                        },
                    )
                    if uncheck_step[0] != 200:
                        raise RuntimeError(f"path step uncheck failed: {uncheck_step!r}")
                    unchecked_state = psql_scalar(
                        pg_port,
                        "select coalesce(array_to_string(done_positions, ','), '') || '|' || status "
                        f"from public.portal_path_enrollments where id = '{path_step_enrollment}'",
                    )
                    if unchecked_state != "1|active":
                        raise RuntimeError(f"path step uncheck diverged: {unchecked_state!r}")
                    recheck_step = rpc(
                        rest_port,
                        active_path_token,
                        "portal_path_step_write",
                        {
                            "p_enrollment_id": path_step_enrollment,
                            "p_position": 2,
                            "p_done": True,
                        },
                    )
                    if recheck_step[0] != 200:
                        raise RuntimeError(f"path step recheck failed: {recheck_step!r}")
                    bad_step = rpc(
                        rest_port,
                        active_path_token,
                        "portal_path_step_write",
                        {
                            "p_enrollment_id": path_step_enrollment,
                            "p_position": 99,
                            "p_done": True,
                        },
                    )
                    if bad_step[0] != 400 or bad_step[1].get("message") != "invalid_practice":
                        raise RuntimeError(f"invalid path step was not refused: {bad_step!r}")
                    for position in (3, 4):
                        finish_step = rpc(
                            rest_port,
                            active_path_token,
                            "portal_path_step_write",
                            {
                                "p_enrollment_id": path_step_enrollment,
                                "p_position": position,
                                "p_done": True,
                            },
                        )
                        if finish_step[0] != 200:
                            raise RuntimeError(f"path step {position} write failed: {finish_step!r}")
                    path_finish_state = psql_scalar(
                        pg_port,
                        "select coalesce(array_to_string(done_positions, ','), '') || '|' || status || '|' || "
                        "case when finished_at is null then 'missing' else 'dated' end "
                        f"from public.portal_path_enrollments where id = '{path_step_enrollment}'",
                    )
                    if path_finish_state != "1,2,3,4|finished|dated":
                        raise RuntimeError(f"atomic path finish diverged: {path_finish_state!r}")
                    print(
                        "wellness path-step atomic-write probe: "
                        + json.dumps(
                            {
                                "concurrent_positions": [1, 2],
                                "done_positions": [1, 2, 3, 4],
                                "finish_dated": True,
                                "invalid_step_refused": True,
                                "uncheck_rechecked": True,
                                "status": "finished",
                            },
                            sort_keys=True,
                        )
                    )

                    practice_exercise_target = "ffffffff-0000-4000-8000-0000000000e1"
                    practice_path_target = "ffffffff-0000-4000-8000-0000000000e2"
                    practice_step_high = 10000 + 996

                    def practice_msg(text: str) -> str:
                        return "'{\"en\":\"" + text + "\",\"fr\":\"" + text + "\"}'::jsonb"

                    existing_exercises = int(psql_scalar(pg_port, "select count(*) from public.portal_exercises"))
                    exercise_fillers = []
                    for index in range(1000 - existing_exercises):
                        exercise_id = page_filler_uuid("30000000", index)
                        exercise_fillers.append(
                            f"('{exercise_id}', 'validation-exercise-{index}', {practice_msg('Exercise ' + str(index))}, "
                            f"{practice_msg('Summary ' + str(index))}, "
                            "'{\"en\":[\"step\"],\"fr\":[\"step\"]}'::jsonb, 'behavioral')"
                        )
                    for start in range(0, len(exercise_fillers), 100):
                        psql(
                            pg_port,
                            "-c",
                            "insert into public.portal_exercises (id, slug, title, summary, steps, category) values\n"
                            + ",\n".join(exercise_fillers[start:start + 100]),
                        )
                    psql(
                        pg_port,
                        "-c",
                        "insert into public.portal_exercises (id, slug, title, summary, steps, category) values "
                        f"('{practice_exercise_target}', 'zz-validation-target', {practice_msg('Target exercise')}, "
                        f"{practice_msg('Target summary')}, "
                        "'{\"en\":[\"target\"],\"fr\":[\"target\"]}'::jsonb, 'zz_validation')",
                    )

                    existing_paths = int(psql_scalar(pg_port, "select count(*) from public.portal_paths"))
                    path_fillers = []
                    for index in range(1000 - existing_paths):
                        path_id = page_filler_uuid("40000000", index)
                        path_fillers.append(
                            f"('{path_id}', 'validation-path-{index}', {practice_msg('Path ' + str(index))}, "
                            f"{practice_msg('Summary ' + str(index))}, 'sleep', "
                            f"'2020-01-01T00:00:00+00:00'::timestamptz + interval '{index} minute')"
                        )
                    for start in range(0, len(path_fillers), 100):
                        psql(
                            pg_port,
                            "-c",
                            "insert into public.portal_paths (id, slug, title, summary, theme, created_at) values\n"
                            + ",\n".join(path_fillers[start:start + 100]),
                        )
                    psql(
                        pg_port,
                        "-c",
                        "insert into public.portal_paths (id, slug, title, summary, theme, created_at) values "
                        f"('{practice_path_target}', 'zz-validation-path', {practice_msg('Target path')}, "
                        f"{practice_msg('Target summary')}, 'sleep', '2028-01-01T00:00:00+00:00')",
                    )

                    practice_step_path = psql_scalar(
                        pg_port,
                        "select id from public.portal_paths where slug = 'gentle-evenings'",
                    )
                    step_values = []
                    for index in range(997):
                        position = 10000 + index
                        step_values.append(
                            f"('{practice_step_path}', {position}, {practice_msg('Step ' + str(position))}, "
                            f"{practice_msg('Body ' + str(position))})"
                        )
                    for start in range(0, len(step_values), 100):
                        psql(
                            pg_port,
                            "-c",
                            "insert into public.portal_path_steps (path_id, position, title, body) values\n"
                            + ",\n".join(step_values[start:start + 100]),
                        )

                    practice_token = jwt(CORE_USER_ID, int(time.time()) + 3600, CORE_EMAIL)
                    exercise_page_status, exercise_first_page = rest_write(
                        rest_port,
                        practice_token,
                        "GET",
                        "portal_exercises?select=id,slug,title,summary,steps,category&order=category",
                    )
                    path_page_status, path_first_page = rest_write(
                        rest_port,
                        practice_token,
                        "GET",
                        "portal_paths?select=id,slug,title,summary,theme,"
                        "steps:portal_path_steps(position,title,body,exercise_slug)&order=created_at",
                    )
                    direct_step_row = next(
                        (row for row in path_first_page if row.get("id") == practice_step_path),
                        None,
                    )
                    direct_step_rows = len(direct_step_row.get("steps", [])) if direct_step_row else 0
                    if (
                        exercise_page_status != 200
                        or len(exercise_first_page) != 1000
                        or any(row.get("id") == practice_exercise_target for row in exercise_first_page)
                        or path_page_status != 200
                        or len(path_first_page) != 1000
                        or any(row.get("id") == practice_path_target for row in path_first_page)
                        or direct_step_rows != 1000
                    ):
                        raise RuntimeError(
                            "the capped practice-catalogue first-page fixture diverged: "
                            f"exercise={exercise_page_status}/{len(exercise_first_page or [])} "
                            f"path={path_page_status}/{len(path_first_page or [])} steps={direct_step_rows}"
                        )
                    practice_probe = run_core_example(
                        Path(core_dir) / "practice-catalogue-device.db",
                        "practice-catalog",
                        gateway_port,
                        practice_exercise_target,
                        practice_path_target,
                        practice_step_path,
                        str(practice_step_high),
                    )
                    practice_expected = {
                        "exercise_rows": 1001,
                        "target_exercise_present": True,
                        "path_rows": 1001,
                        "target_path_present": True,
                        "target_path_step_rows": 1001,
                        "target_step_present": True,
                    }
                    for key, want in practice_expected.items():
                        if practice_probe.get(key) != want:
                            raise RuntimeError(
                                "complete practice-catalogue paging omitted server-held rows: "
                                f"{key}={practice_probe.get(key)!r} want={want!r} result={practice_probe!r}"
                            )
                    print(
                        "wellness core practice-catalogue pagination probe: "
                        + json.dumps(
                            {
                                "direct_embedded_step_rows": direct_step_rows,
                                "direct_exercise_rows": len(exercise_first_page),
                                "direct_path_rows": len(path_first_page),
                                "exercise_rows": practice_probe.get("exercise_rows"),
                                "path_rows": practice_probe.get("path_rows"),
                                "target_exercise_present": practice_probe.get("target_exercise_present"),
                                "target_path_present": practice_probe.get("target_path_present"),
                                "target_path_step_rows": practice_probe.get("target_path_step_rows"),
                                "target_step_present": practice_probe.get("target_step_present"),
                            },
                            sort_keys=True,
                        )
                    )

            finally:
                gateway.shutdown()
                gateway.server_close()

            print(
                "member-row sync PostgREST concurrency passed: "
                "journal retry/key-conflict/device/delete races, legacy direct "
                "delete ordering, never-present delete ordering, record delete "
                "race, conditional journal, record, guide, habit, habit-tick, check-in and journey-consent write evidence, "
                "clock-skew evidence, the real public Wellness core upsert/delete round trip, "
                "and multi-device convergence. It also proves same-row conflict preservation for journal, record, guide, habit, habit-tick, check-in and journey-consent rows, "
                "plus explicit journal, record, guide, habit-row, habit-tick, journey-consent and check-in/day-mode conflict-resolution reconciliation, including a conflict outside the recent pull window "
                "and exact public record, guide, habit-row, habit-tick, journey-consent and check-in/day-mode conflict visibility"
            )
        finally:
            docker("rm", "-f", rest_name, check=False)
    finally:
        docker("rm", "-f", pg_name, check=False)


if __name__ == "__main__":
    main()
