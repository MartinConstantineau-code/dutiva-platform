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
OP_NEW_DELETE = "10000000-0000-4000-8000-0000000003e3"
OP_NEW_CREATE = "10000000-0000-4000-8000-0000000003f3"
ROW_NEW = "00000000-0000-4000-8000-000000000513"
ROW_LEGACY = "00000000-0000-4000-8000-000000000613"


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


def jwt(sub: str, expires_at: int) -> str:
    def part(value) -> str:
        raw = json.dumps(value, separators=(",", ":")).encode()
        return base64.urlsafe_b64encode(raw).decode().rstrip("=")

    header = part({"alg": "HS256", "typ": "JWT"})
    claims = part({
        "iss": "supabase-demo",
        "role": "authenticated",
        "sub": sub,
        "email": "sync-race@test.dev",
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
        deadline = time.time() + 30
        stable_reads = 0
        while True:
            ready = docker("exec", pg_name, "pg_isready", "-U", "postgres", check=False)
            if ready.returncode == 0:
                try:
                    if psql_scalar(pg_port, "select 1") == "1":
                        stable_reads += 1
                    else:
                        stable_reads = 0
                except RuntimeError:
                    stable_reads = 0
                # The image's initialization postmaster can accept a probe and
                # then stop before the final server starts. Require two real
                # reads before applying the schema.
                if stable_reads >= 2:
                    break
            if time.time() >= deadline:
                raise RuntimeError("disposable PostgreSQL did not become ready")
            time.sleep(0.5)

        psql(pg_port, "-f", TESTS / "local_shims.sql")
        with tempfile.TemporaryDirectory(prefix="wellness-postgrest-sql-") as rewritten:
            rewrite_dir = Path(rewritten)
            for migration in sorted(MIGRATIONS.glob("*.sql")):
                target = rewrite_dir / migration.name
                target.write_text(local_rewrite(migration.read_text()), encoding="utf-8")
                psql(pg_port, "-f", target)

        psql(pg_port, "-f", TESTS / "journal_sync_race_setup.sql")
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

            print(
                "member-row sync PostgREST concurrency passed: "
                "journal retry/key-conflict/device/delete races, legacy direct "
                "delete ordering, never-present delete ordering, and record delete "
                "race all server-ordered"
            )
        finally:
            docker("rm", "-f", rest_name, check=False)
    finally:
        docker("rm", "-f", pg_name, check=False)


if __name__ == "__main__":
    main()
