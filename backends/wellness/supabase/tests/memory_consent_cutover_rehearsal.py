#!/usr/bin/env python3
"""Memory consent-v2 production-cutover rehearsal against disposable PostgreSQL.

Replays the exact production staging the runbook prescribes: the migration
history as it existed before the consent-v2 migration, real pre-v2 member rows
written through the legacy web surface (`portal_mira_memories`, mirrored into
the vault as the production mirror trigger does), then the consent-v2
migration and every later migration, then the same verification SQL the
production cutover runs. The container is a disposable loopback-only fixture:
it proves the migration sequence and its data preservation; it is not a
Supabase project, a production deployment, a production migration or a
member-data test.
"""
from __future__ import annotations

import os
from pathlib import Path
import re
import shutil
import socket
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[4]
MIGRATIONS = ROOT / "backends/wellness/supabase/migrations"
TESTS = ROOT / "backends/wellness/supabase/tests"
POSTGRES_IMAGE = "postgres:18"
CONSENT_V2 = "20261207000000_portal_memory_consent_v2.sql"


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


def psql(port: int, *args, check=True):
    env = os.environ.copy()
    env["PGPASSWORD"] = "postgres"
    return run([
        "psql", "-h", "127.0.0.1", "-p", str(port), "-U", "postgres",
        "-v", "ON_ERROR_STOP=1", *args,
    ], env=env, check=check)


def psql_scalar(port: int, sql: str) -> str:
    return psql(port, "-At", "-c", sql).stdout.strip()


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


def apply_migrations(port: int, names: list[str], rewrite_dir: Path):
    for name in names:
        target = rewrite_dir / name
        target.write_text(local_rewrite((MIGRATIONS / name).read_text()), encoding="utf-8")
        psql(port, "-f", target)


def main() -> int:
    for executable in ("docker", "psql"):
        if not shutil.which(executable):
            raise RuntimeError(f"{executable} is required")
    names = sorted(path.name for path in MIGRATIONS.glob("*.sql"))
    if CONSENT_V2 not in names:
        raise RuntimeError(f"{CONSENT_V2} is not in the migration chain")
    cut = names.index(CONSENT_V2)
    before, after = names[:cut], names[cut:]
    suffix = f"{os.getpid()}-{int(time.time())}"
    pg_name = f"consent-cutover-pg-{suffix}"
    pg_port = free_port()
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
        with tempfile.TemporaryDirectory(prefix="consent-cutover-sql-") as rewritten:
            rewrite_dir = Path(rewritten)
            psql(pg_port, "-f", TESTS / "local_shims.sql")
            print(f"applying {len(before)} pre-v2 migrations", flush=True)
            apply_migrations(pg_port, before, rewrite_dir)

            pre_columns = psql_scalar(pg_port, """
select count(*) from information_schema.columns
 where table_schema = 'public' and table_name = 'portal_memory_items'
   and column_name in ('consent_revision', 'change_seq');
""")
            if pre_columns != "0":
                raise RuntimeError(f"pre-v2 schema unexpectedly carries v2 columns: {pre_columns}")

            print("writing pre-v2 member rows through the legacy surface", flush=True)
            psql(pg_port, "-f", TESTS / "memory_consent_cutover_fixture.sql")

            mirrored = psql_scalar(pg_port, """
select count(*) from public.portal_memory_items
 where user_id = '44444444-4444-4444-8444-444444444444'
   and assistant_consent_at is not null and confirmed_at is not null;
""")
            if mirrored != "2":
                raise RuntimeError(f"legacy mirror did not carry the pre-v2 rows as consented: {mirrored}")
            print("pre-v2 state: 2 legacy rows mirrored into the vault with positive consent", flush=True)

            print(f"applying the consent-v2 migration and {len(after) - 1} later migrations", flush=True)
            apply_migrations(pg_port, after, rewrite_dir)

            print("running the production cutover verification", flush=True)
            verified = psql(pg_port, "-f", TESTS / "memory_consent_cutover_verify.sql", check=False)
            print(verified.stdout, flush=True)
            if verified.returncode != 0:
                print("memory consent cutover rehearsal FAILED")
                return 1
            assertions = len(re.findall(r"\(1 row\)", verified.stdout))
            print(f"cutover verification passed: {assertions} exact assertions")
            print("memory consent cutover rehearsal passed")
            return 0
    finally:
        docker("rm", "-f", pg_name, check=False)


if __name__ == "__main__":
    raise SystemExit(main())
