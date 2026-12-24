#!/usr/bin/env python3
"""Disposable PostgreSQL/PostgREST evidence for Sentinel membership ceilings."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
from http.server import ThreadingHTTPServer

TESTS = Path(__file__).resolve().parent
sys.path.insert(0, str(TESTS))
import sentinel_live_postgrest as live  # noqa: E402

ROOT = live.ROOT
PG = "dutiva-sentinel-ceiling-pg"
REST = "dutiva-sentinel-ceiling-rest"
ROWS = 1001
CAP = 1000


def main():
    subprocess.run(["docker", "rm", "-f", PG], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    subprocess.run(["docker", "rm", "-f", REST], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    proxy = None
    tempdir = Path(tempfile.mkdtemp(prefix="sentinel-ceiling-paging-"))
    try:
        live.docker(
            "run", "--rm", "-d", "--name", PG,
            "-e", "POSTGRES_PASSWORD=test",
            "-p", "127.0.0.1::5432", "postgres:18",
            stdout=subprocess.DEVNULL,
        )
        port_line = subprocess.check_output(["docker", "port", PG, "5432/tcp"], text=True).strip().splitlines()[0]
        pg_port = int(port_line.rsplit(":", 1)[1])
        env = os.environ.copy()
        env["PGPASSWORD"] = "test"
        subprocess.run(
            ["bash", str(ROOT / "tool" / "wait_postgres.sh"), "127.0.0.1", str(pg_port), "postgres", "postgres"],
            check=True,
            env=env,
        )
        subprocess.run(
            [
                "psql", "-X", "-v", "ON_ERROR_STOP=1", "-h", "127.0.0.1", "-p", str(pg_port),
                "-U", "postgres", "-d", "postgres", "-f", str(TESTS / "sentinel_live_fixture.sql"),
            ],
            cwd=TESTS,
            env=env,
            check=True,
            stdout=subprocess.DEVNULL,
        )

        orgs = [f"10000000-0000-4000-8000-{index:012x}" for index in range(ROWS)]
        members = [f"20000000-0000-4000-8000-{index:012x}" for index in range(ROWS)]
        for offset in range(0, ROWS, 100):
            org_values = []
            member_values = []
            for index in range(offset, min(offset + 100, ROWS)):
                org_values.append(f"('{orgs[index]}', 'Ceiling Fixture {index:04}', '{live.USER}')")
                member_values.append(f"('{members[index]}', '{orgs[index]}', '{live.USER}', 'member')")
            live.psql(pg_port, 
                "insert into public.organizations (id, name, created_by) values "
                + ",\n".join(org_values)
                + ";"
            )
            live.psql(pg_port,
                "insert into public.organization_members (id, organization_id, user_id, role) values "
                + ",\n".join(member_values)
                + ";"
            )

        rest_password = live.secrets.token_urlsafe(18)
        live.psql(pg_port, f"alter role authenticator login password '{rest_password}' noinherit;")
        rest_uri = f"postgres://authenticator:{rest_password}@127.0.0.1:{pg_port}/postgres"
        live.docker(
            "run", "--rm", "-d", "--name", REST, "--network", "host",
            "-e", f"PGRST_DB_URI={rest_uri}",
            "-e", "PGRST_DB_SCHEMAS=public",
            "-e", "PGRST_DB_ANON_ROLE=anon",
            "-e", f"PGRST_JWT_SECRET={live.JWT_SECRET}",
            "-e", f"PGRST_SERVER_PORT={live.REST_PORT}",
            "-e", "PGRST_SERVER_HOST=127.0.0.1",
            "-e", f"PGRST_DB_MAX_ROWS={CAP}",
            "postgrest/postgrest:v14.1",
            stdout=subprocess.DEVNULL,
        )
        id_list = ",".join(orgs)
        capped_request = urllib.request.Request(
            f"http://127.0.0.1:{live.REST_PORT}/organizations?select=id&id=in.({id_list})",
            headers={"authorization": "Bearer " + live.member_jwt(), "apikey": "disposable-anon-key"},
        )
        capped_rows = None
        for _ in range(60):
            try:
                with urllib.request.urlopen(capped_request, timeout=2) as answer:
                    capped_rows = json.loads(answer.read())
                break
            except Exception:
                time.sleep(0.5)
        if capped_rows is None:
            logs = subprocess.run(
                ["docker", "logs", REST], text=True,
                stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            ).stdout
            raise RuntimeError(f"PostgREST capped organization query did not become ready\n{logs}")
        print(json.dumps({
            "capped_direct_organization_rows": len(capped_rows),
            "membership_rows": ROWS,
        }, sort_keys=True))
        if len(capped_rows) != CAP:
            raise RuntimeError(f"direct capped organizations fixture invalid: {len(capped_rows)}")

        live.SupabaseShapeProxy.rest_paths = []
        proxy = ThreadingHTTPServer(("127.0.0.1", live.PROXY_PORT), live.SupabaseShapeProxy)
        threading.Thread(target=proxy.serve_forever, daemon=True).start()
        test_env = os.environ.copy()
        test_env.update({
            "SENTINEL_LIVE_API_URL": f"http://127.0.0.1:{live.PROXY_PORT}",
            "SENTINEL_LIVE_ANON_KEY": "disposable-anon-key",
            "SENTINEL_LIVE_ACCESS_TOKEN": live.member_jwt(),
            "SENTINEL_LIVE_USER_ID": live.USER,
            "SENTINEL_LIVE_DB": str(tempdir / "sentinel-ceiling.db"),
        })
        try:
            out = live.cargo_test("sentinel_live_membership_ceiling", test_env)
        except RuntimeError as failure:
            print(failure)
            raise
        print(out, end="")
        dependent_reads = len(live.SupabaseShapeProxy.rest_paths)
        print(f"SENTINEL_LIVE_ORGANIZATION_DEPENDENT_READS={dependent_reads}")
        if "SENTINEL_LIVE_MEMBERSHIP_CEILING_PASSED" not in out:
            raise RuntimeError("live core completion marker absent")
        if dependent_reads != 0:
            raise RuntimeError("membership ceiling still uses a capped dependent organizations read")
        print("SENTINEL MEMBERSHIP CEILING POSTGREST PASSED")
    finally:
        if proxy is not None:
            proxy.shutdown()
            proxy.server_close()
        subprocess.run(["docker", "rm", "-f", REST], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        subprocess.run(["docker", "rm", "-f", PG], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        shutil.rmtree(tempdir, ignore_errors=True)


if __name__ == "__main__":
    main()
