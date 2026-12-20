#!/usr/bin/env python3
"""Concurrent Invest row-sync evidence through real PostgREST.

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
OP_SAME = "88888888-0000-4000-8000-000000000001"
ROW_SAME = "78787878-0000-4000-8000-000000000001"
OP_EDIT_A = "88888888-0000-4000-8000-000000000002"
OP_EDIT_B = "88888888-0000-4000-8000-000000000003"
ROW_EDIT = "78787878-0000-4000-8000-000000000002"
OP_RACE_UPSERT = "88888888-0000-4000-8000-000000000004"
OP_RACE_DELETE = "88888888-0000-4000-8000-000000000005"
ROW_RACE = "78787878-0000-4000-8000-000000000003"
ROW_LEGACY = "78787878-0000-4000-8000-000000000004"
ROW_RPC_DIRECT = "78787878-0000-4000-8000-000000000005"
ROW_MERGE = "78787878-0000-4000-8000-000000000006"
ROW_UPPER = "78787878-0000-4000-8000-00000000000a"
OP_RPC_DIRECT_DELETE = "88888888-0000-4000-8000-000000000006"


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


def jwt(sub: str, expires_at: int) -> str:
    def part(value) -> str:
        raw = json.dumps(value, separators=(",", ":")).encode()
        return base64.urlsafe_b64encode(raw).decode().rstrip("=")

    header = part({"alg": "HS256", "typ": "JWT"})
    claims = part({
        "iss": "supabase-demo",
        "role": "authenticated",
        "sub": sub,
        "email": "row-sync@test.dev",
        "iat": expires_at - 7200,
        "exp": expires_at,
    })
    signed = f"{header}.{claims}".encode()
    signature = base64.urlsafe_b64encode(
        hmac.new(JWT_SECRET.encode(), signed, hashlib.sha256).digest()
    ).decode().rstrip("=")
    return f"{header}.{claims}.{signature}"


def request(port: int, token: str, method: str, path: str, payload=None, prefer: str | None = None):
    body = None if payload is None else json.dumps(payload, separators=(",", ":")).encode()
    headers = {
        "content-type": "application/json",
        "authorization": f"Bearer {token}",
    }
    if prefer is not None:
        headers["prefer"] = prefer
    req = urllib.request.Request(
        f"http://127.0.0.1:{port}/{path}",
        data=body,
        method=method,
        headers=headers,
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


def rpc(port: int, token: str, payload: dict):
    return request(port, token, "POST", "rpc/invest_row_sync_write", payload)


def rest_write(port: int, token: str, method: str, path: str, payload=None, prefer: str | None = None):
    return request(port, token, method, path, payload, prefer)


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


def write_payload(operation: str, row: str, op: str, symbol: str | None = None):
    return {
        "p_operation_id": operation,
        "p_table": "invest_watchlist",
        "p_row_id": row,
        "p_op": op,
        "p_body": {} if symbol is None else {"asset_class": "etf", "symbol": symbol},
    }


def key_conflict(result) -> bool:
    return result[0] == 400 and isinstance(result[1], dict) and result[1].get("message") == "key_conflict"


def race_two(port: int, token: str, first: dict, second: dict):
    import threading
    barrier = threading.Barrier(3)

    def one(payload):
        barrier.wait()
        return rpc(port, token, payload)

    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        a = pool.submit(one, first)
        b = pool.submit(one, second)
        barrier.wait()
        return a.result(), b.result()


def wait_for_sleeping_write(pg_port: int):
    deadline = time.time() + 8
    while time.time() < deadline:
        count = psql_scalar(
            pg_port,
            "select count(*) from pg_stat_activity "
            "where pid <> pg_backend_pid() and wait_event_type = 'Timeout'",
        )
        if count != "0":
            return
        time.sleep(0.03)
    raise RuntimeError("timed row-sync write did not reach its test pause")


def row_tombstone_state(pg_port: int, row: str) -> str:
    return psql_scalar(
        pg_port,
        "select (select count(*) from public.invest_watchlist "
        f"where id = '{row}') || '|' || "
        "(select count(*) from public.invest_sync_tombstones "
        f"where user_id = '{USER_ID}' and coll = 'invest_watchlist' and row_id in "
        f"('{row}', upper('{row}')))",
    )


def watchlist_body(row: str, symbol: str, user: str = USER_ID):
    return {
        "id": row,
        "user_id": user,
        "asset_class": "etf",
        "symbol": symbol,
    }


def expect_2xx(result, label: str):
    if result[0] < 200 or result[0] >= 300:
        raise RuntimeError(f"{label} failed through PostgREST: {result!r}")


def main():
    if not shutil.which("docker"):
        raise RuntimeError("docker is required for the disposable PostgreSQL/PostgREST containers")
    if not shutil.which("psql"):
        raise RuntimeError("psql is required for the disposable PostgreSQL fixture")

    suffix = f"{os.getpid()}-{int(time.time())}"
    pg_name = f"invest-row-sync-pg-{suffix}"
    rest_name = f"invest-row-sync-rest-{suffix}"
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
                if stable_reads >= 2:
                    break
            if time.time() >= deadline:
                raise RuntimeError("disposable PostgreSQL did not become ready")
            time.sleep(0.5)

        psql(pg_port, "-f", TESTS / "local_shims.sql")
        for migration in sorted(MIGRATIONS.glob("*.sql")):
            psql(pg_port, "-f", migration)
        psql(pg_port, "-c", "\n".join([
            "create role authenticator login password 'postgrest' noinherit;",
            "grant anon, authenticated to authenticator;",
            f"insert into auth.users (id, email, email_confirmed_at) values ('{USER_ID}', 'row-sync@test.dev', now());",
            f"insert into public.invest_access (user_id, role, granted_by) values ('{USER_ID}', 'client', 'test');",
        ]))

        docker(
            "run", "--rm", "-d", "--name", rest_name, "--network", "host",
            "-e", f"PGRST_DB_URI=postgresql://authenticator:postgrest@127.0.0.1:{pg_port}/postgres",
            "-e", "PGRST_DB_SCHEMAS=public",
            "-e", "PGRST_DB_ANON_ROLE=anon",
            "-e", f"PGRST_JWT_SECRET={JWT_SECRET}",
            "-e", f"PGRST_SERVER_PORT={rest_port}",
            POSTGREST_IMAGE,
        )
        try:
            wait_for_postgrest(rest_port)
            token = jwt(USER_ID, int(time.time()) + 3600)

            same = write_payload(OP_SAME, ROW_SAME, "upsert", "XEQT.TO")
            same_a, same_b = race_two(rest_port, token, same, dict(same))
            if same_a[0] != 200 or same_b[0] != 200 or same_a[1] != same_b[1]:
                raise RuntimeError(f"exact concurrent retry failed: {same_a!r} / {same_b!r}")
            same_state = psql_scalar(
                pg_port,
                "select (select count(*) from public.invest_watchlist "
                f"where id = '{ROW_SAME}' and symbol = 'XEQT.TO') || '|' || "
                "(select count(*) from public.invest_sync_operations "
                f"where user_id = '{USER_ID}' and operation_id = '{OP_SAME}')",
            )
            if same_state != "1|1":
                raise RuntimeError(f"exact concurrent retry state failed: {same_state}")

            altered = write_payload(OP_SAME, ROW_SAME, "upsert", "VFV.TO")
            altered_result = rpc(rest_port, token, altered)
            if not key_conflict(altered_result):
                raise RuntimeError(f"altered operation reuse was not key_conflict: {altered_result!r}")
            exact_after = rpc(rest_port, token, same)
            if exact_after[0] != 200 or exact_after[1] != same_a[1]:
                raise RuntimeError(f"exact retry after key conflict failed: {exact_after!r} / {same_a!r}")

            edit_a = write_payload(OP_EDIT_A, ROW_EDIT, "upsert", "XIC.TO")
            edit_b = write_payload(OP_EDIT_B, ROW_EDIT, "upsert", "VCN.TO")
            edit_a_result, edit_b_result = race_two(rest_port, token, edit_a, edit_b)
            if edit_a_result[0] != 200 or edit_b_result[0] != 200:
                raise RuntimeError(f"concurrent device writes failed: {edit_a_result!r} / {edit_b_result!r}")
            edit_state = psql_scalar(
                pg_port,
                "select (select symbol || '|' || sync_revision from public.invest_watchlist "
                f"where id = '{ROW_EDIT}') || '|' || "
                "(select count(*) from public.invest_sync_operations "
                f"where user_id = '{USER_ID}' and row_id = '{ROW_EDIT}') || '|' || "
                "(select max((result->>'revision')::bigint) from public.invest_sync_operations "
                f"where user_id = '{USER_ID}' and row_id = '{ROW_EDIT}')",
            )
            parts = edit_state.split("|")
            if len(parts) != 4 or parts[0] not in ("XIC.TO", "VCN.TO") or parts[2] != "2" or parts[1] != parts[3]:
                raise RuntimeError(f"concurrent device ordering failed: {edit_state}")

            # A valid tombstone already exists for a row whose create has not
            # reached the server. Stretch the upsert's tombstone retirement,
            # then admit an independent delete through a second HTTP request.
            psql(pg_port, "-c", f"""
insert into public.invest_sync_tombstones (user_id, coll, row_id, deleted_at)
values ('{USER_ID}', 'invest_watchlist', '{ROW_RACE}', now());
create or replace function public.test_invest_postgrest_delete_pause()
returns trigger
language plpgsql
as $test$
begin
  if old.coll = 'invest_watchlist' and old.row_id = '{ROW_RACE}' then
    perform pg_sleep(0.7);
  end if;
  return old;
end;
$test$;
drop trigger if exists test_invest_postgrest_delete_pause on public.invest_sync_tombstones;
create trigger test_invest_postgrest_delete_pause
  before delete on public.invest_sync_tombstones
  for each row execute function public.test_invest_postgrest_delete_pause();
""")
            race_upsert = write_payload(OP_RACE_UPSERT, ROW_RACE, "upsert", "ZCN.TO")
            race_delete = write_payload(OP_RACE_DELETE, ROW_RACE, "delete")
            with concurrent.futures.ThreadPoolExecutor(max_workers=1) as pool:
                upsert_future = pool.submit(rpc, rest_port, token, race_upsert)
                wait_for_sleeping_write(pg_port)
                race_delete_result = rpc(rest_port, token, race_delete)
                race_upsert_result = upsert_future.result()
            if race_upsert_result[0] != 200 or race_delete_result[0] != 200:
                raise RuntimeError(
                    "never-present delete/upsert race failed through PostgREST: "
                    f"{race_upsert_result!r} / {race_delete_result!r}"
                )
            race_state = psql_scalar(
                pg_port,
                "select (select count(*) from public.invest_watchlist "
                f"where id = '{ROW_RACE}') || '|' || "
                "(select count(*) from public.invest_sync_tombstones "
                f"where user_id = '{USER_ID}' and coll = 'invest_watchlist' and row_id = '{ROW_RACE}') || '|' || "
                "(select count(*) from public.invest_sync_operations "
                f"where user_id = '{USER_ID}' and operation_id in ('{OP_RACE_UPSERT}', '{OP_RACE_DELETE}')) || '|' || "
                "(select (result->>'revision')::bigint from public.invest_sync_operations "
                f"where user_id = '{USER_ID}' and operation_id = '{OP_RACE_DELETE}') || '|' || "
                "(select (result->>'revision')::bigint from public.invest_sync_operations "
                f"where user_id = '{USER_ID}' and operation_id = '{OP_RACE_UPSERT}')",
            )
            parts = race_state.split("|")
            if len(parts) != 5 or parts[:3] != ["0", "1", "2"] or int(parts[3]) <= int(parts[4]):
                raise RuntimeError(f"never-present delete/upsert race ordering failed: {race_state}")

            # The exact original cutover shape: direct row delete, then a
            # separate tombstone upsert. The row trigger has already written
            # the tombstone; the legacy follow-up must remain a successful
            # server-stamped refresh rather than a compatibility failure.
            direct_insert = rest_write(
                rest_port, token, "POST", "invest_watchlist",
                watchlist_body(ROW_LEGACY, "XBB.TO"), prefer="return=minimal",
            )
            expect_2xx(direct_insert, "legacy direct insert")
            direct_delete = rest_write(
                rest_port, token, "DELETE",
                f"invest_watchlist?id=eq.{ROW_LEGACY}&user_id=eq.{USER_ID}",
            )
            expect_2xx(direct_delete, "legacy direct row delete")
            if row_tombstone_state(pg_port, ROW_LEGACY) != "0|1":
                raise RuntimeError(f"legacy direct delete did not write its tombstone: {row_tombstone_state(pg_port, ROW_LEGACY)}")
            legacy_tombstone = {
                "user_id": USER_ID,
                "coll": "invest_watchlist",
                "row_id": ROW_LEGACY,
                "deleted_at": "1999-01-01T00:00:00Z",
            }
            followup = rest_write(
                rest_port, token, "POST",
                "invest_sync_tombstones?on_conflict=user_id,coll,row_id",
                legacy_tombstone,
                prefer="resolution=merge-duplicates,return=minimal",
            )
            expect_2xx(followup, "legacy tombstone follow-up")
            stamped = psql_scalar(
                pg_port,
                "select case when deleted_at > now() - interval '1 minute' and sync_revision is not null "
                "then 1 else 0 end from public.invest_sync_tombstones "
                f"where user_id = '{USER_ID}' and coll = 'invest_watchlist' and row_id = '{ROW_LEGACY}'",
            )
            if stamped != "1":
                raise RuntimeError("legacy tombstone follow-up was not server stamped")
            erase = rest_write(
                rest_port, token, "DELETE",
                f"invest_sync_tombstones?user_id=eq.{USER_ID}&coll=eq.invest_watchlist&row_id=eq.{ROW_LEGACY}",
            )
            expect_2xx(erase, "direct tombstone delete attempt")
            if row_tombstone_state(pg_port, ROW_LEGACY) != "0|1":
                raise RuntimeError("direct tombstone delete erased ordering evidence")

            restore = rest_write(
                rest_port, token, "POST", "invest_watchlist",
                watchlist_body(ROW_LEGACY, "XBB.TO"), prefer="return=minimal",
            )
            expect_2xx(restore, "legacy row restore")
            if row_tombstone_state(pg_port, ROW_LEGACY) != "1|0":
                raise RuntimeError(f"legacy row restore did not retire tombstone: {row_tombstone_state(pg_port, ROW_LEGACY)}")
            late_followup = rest_write(
                rest_port, token, "POST",
                "invest_sync_tombstones?on_conflict=user_id,coll,row_id",
                legacy_tombstone,
                prefer="resolution=merge-duplicates,return=minimal",
            )
            expect_2xx(late_followup, "late legacy tombstone follow-up")
            if row_tombstone_state(pg_port, ROW_LEGACY) != "1|0":
                raise RuntimeError("late legacy tombstone follow-up recreated deletion evidence")

            # An RPC delete of a never-present row leaves evidence that a later
            # legacy direct create retires through the same write transaction.
            rpc_delete = rpc(
                rest_port, token,
                write_payload(OP_RPC_DIRECT_DELETE, ROW_RPC_DIRECT, "delete"),
            )
            if rpc_delete[0] != 200:
                raise RuntimeError(f"RPC never-present delete failed: {rpc_delete!r}")
            direct_after_rpc = rest_write(
                rest_port, token, "POST", "invest_watchlist",
                watchlist_body(ROW_RPC_DIRECT, "VUN.TO"), prefer="return=minimal",
            )
            expect_2xx(direct_after_rpc, "legacy direct insert after RPC delete")
            if row_tombstone_state(pg_port, ROW_RPC_DIRECT) != "1|0":
                raise RuntimeError("legacy direct insert after RPC delete did not retire tombstone")

            # A non-canonical valid UUID key is the same server row. The legacy
            # write is canonicalized before evidence is stored, so the restored
            # row retires it rather than leaving row plus tombstone.
            upper_key = ROW_UPPER[:-1] + ROW_UPPER[-1].upper()
            upper_tombstone = {
                "user_id": USER_ID,
                "coll": "invest_watchlist",
                "row_id": upper_key,
                "deleted_at": "1999-01-01T00:00:00Z",
            }
            upper_write = rest_write(
                rest_port, token, "POST",
                "invest_sync_tombstones?on_conflict=user_id,coll,row_id",
                upper_tombstone,
                prefer="resolution=merge-duplicates,return=minimal",
            )
            expect_2xx(upper_write, "uppercase legacy tombstone write")
            upper_restore = rest_write(
                rest_port, token, "POST", "invest_watchlist",
                watchlist_body(ROW_UPPER, "VIU.TO"), prefer="return=minimal",
            )
            expect_2xx(upper_restore, "uppercase legacy row restore")
            if row_tombstone_state(pg_port, ROW_UPPER) != "1|0":
                raise RuntimeError("uppercase tombstone key was not retired by the row restore")

            # Race the exact legacy existing-row shape through HTTP: direct
            # delete against direct merge-upsert. The delete is stretched while
            # writing tombstone evidence; the upsert must join admission rather
            # than overwrite the evidence outside the protocol.
            seed_merge = rest_write(
                rest_port, token, "POST", "invest_watchlist",
                watchlist_body(ROW_MERGE, "VCE.TO"), prefer="return=minimal",
            )
            expect_2xx(seed_merge, "legacy merge seed insert")
            psql(pg_port, "-c", f"""
create or replace function public.test_invest_postgrest_insert_pause()
returns trigger
language plpgsql
as $test$
begin
  if new.coll = 'invest_watchlist' and new.row_id = '{ROW_MERGE}' then
    perform pg_sleep(0.7);
  end if;
  return new;
end;
$test$;
drop trigger if exists test_invest_postgrest_insert_pause on public.invest_sync_tombstones;
create trigger test_invest_postgrest_insert_pause
  before insert on public.invest_sync_tombstones
  for each row execute function public.test_invest_postgrest_insert_pause();
""")
            merge_body = watchlist_body(ROW_MERGE, "VCE.TO")
            with concurrent.futures.ThreadPoolExecutor(max_workers=1) as pool:
                delete_future = pool.submit(
                    rest_write, rest_port, token, "DELETE",
                    f"invest_watchlist?id=eq.{ROW_MERGE}&user_id=eq.{USER_ID}",
                )
                wait_for_sleeping_write(pg_port)
                merge_result = rest_write(
                    rest_port, token, "POST", "invest_watchlist",
                    merge_body, prefer="resolution=merge-duplicates,return=minimal",
                )
                delete_result = delete_future.result()
            expect_2xx(delete_result, "legacy raced direct delete")
            expect_2xx(merge_result, "legacy raced merge-upsert")
            if row_tombstone_state(pg_port, ROW_MERGE) != "1|0":
                raise RuntimeError(
                    "legacy merge-upsert/delete race left invalid state: "
                    f"{row_tombstone_state(pg_port, ROW_MERGE)}"
                )

            print(
                "invest row-sync PostgREST concurrency passed: exact retry/key conflict, "
                "device-order and never-present races, legacy direct delete/upsert compatibility, "
                "late/uppercase tombstones, RPC-delete/direct-create, and merge/delete race"
            )
        finally:
            docker("rm", "-f", rest_name, check=False)
    finally:
        docker("rm", "-f", pg_name, check=False)


if __name__ == "__main__":
    main()
