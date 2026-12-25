#!/usr/bin/env python3
"""Disposable PostgreSQL/PostgREST evidence for complete Sentinel estate paging."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request
from http.server import ThreadingHTTPServer

TESTS = Path(__file__).resolve().parent
sys.path.insert(0, str(TESTS))
import sentinel_live_postgrest as live  # noqa: E402

ROOT = live.ROOT
PG = "dutiva-sentinel-estate-pg"
REST = "dutiva-sentinel-estate-rest"


def main():
    subprocess.run(["docker", "rm", "-f", PG], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    subprocess.run(["docker", "rm", "-f", REST], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    proxy = None
    tempdir = Path(tempfile.mkdtemp(prefix="sentinel-estate-paging-"))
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

        org = "00000000-0000-4000-8000-0000000000e0"
        live.psql(pg_port, f"""
            insert into public.organizations (id, name, created_by)
            values ('{org}', 'Estate paging live', '{live.USER}')
            on conflict (id) do nothing;
            insert into public.organization_members (organization_id, user_id, role)
            values ('{org}', '{live.USER}', 'owner')
            on conflict (organization_id, user_id) do nothing;
        """)
        oldest = "00000000-0000-4000-8000-000000000001"
        highest = "ffffffff-ffff-4fff-bfff-ffffffffffff"
        values = []
        for index in range(501):
            row_id = oldest if index == 0 else highest if index == 500 else (
                f"00000000-0000-4000-8000-{index + 1:012x}"
            )
            minute = index % 60
            hour = index // 60
            seen = f"2026-12-20 {hour:02d}:{minute:02d}:00+00"
            eval_detail = (
                '{"observed":"missing","expected":"v=DMARC1",'
                '"lineEn":"No record","lineFr":"Aucun enregistrement"}'
            )
            values.append(
                "('{id}', '{org}', 'dns_record', 'high', 'new', 'dmarc_missing', "
                "'k-{id}', '{detail}'::jsonb, 'DMARC is missing', 'DMARC est absent', "
                "'', '', '{seen}', '{seen}')".format(
                    id=row_id, org=org, detail=eval_detail, seen=seen,
                )
            )
        insert_sql = """
            insert into public.sentinel_findings (
              id, organization_id, kind, severity, status, signature, dedupe_key,
              eval_detail, title_en, title_fr, body_en, body_fr, first_seen_at, last_seen_at
            ) values
        """
        for offset in range(0, len(values), 50):
            live.psql(pg_port, insert_sql + ",\n".join(values[offset:offset + 50]) + ";")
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
            "-e", "PGRST_DB_MAX_ROWS=500",
            "postgrest/postgrest:v14.1",
            stdout=subprocess.DEVNULL,
        )
        capped_request = urllib.request.Request(
            "http://127.0.0.1:%d/sentinel_findings?select=id&organization_id=eq.%s"
            "&order=last_seen_at.desc&limit=2000" % (live.REST_PORT, org),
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
            raise RuntimeError(f"PostgREST capped query did not become ready\n{logs}")
        print(json.dumps({
            "capped_direct_rows": len(capped_rows),
            "capped_oldest_absent": all(row["id"] != oldest for row in capped_rows),
        }, sort_keys=True))

        proxy = ThreadingHTTPServer(("127.0.0.1", live.PROXY_PORT), live.SupabaseShapeProxy)
        threading.Thread(target=proxy.serve_forever, daemon=True).start()
        test_env = os.environ.copy()
        test_env.update({
            "SENTINEL_LIVE_API_URL": f"http://127.0.0.1:{live.PROXY_PORT}",
            "SENTINEL_LIVE_ANON_KEY": "disposable-anon-key",
            "SENTINEL_LIVE_ACCESS_TOKEN": live.member_jwt(),
            "SENTINEL_LIVE_USER_ID": live.USER,
            "SENTINEL_LIVE_DB": str(tempdir / "sentinel-estate.db"),
        })
        try:
            out = live.cargo_test("sentinel_live_estate_paging", test_env)
        except RuntimeError as failure:
            print(failure)
            raise
        print(out, end="")
        if "SENTINEL_LIVE_ESTATE_PAGING_PASSED" not in out:
            raise RuntimeError("live core completion marker absent")
        print("SENTINEL ESTATE PAGING POSTGREST PASSED")
    finally:
        if proxy is not None:
            proxy.shutdown()
            proxy.server_close()
        subprocess.run(["docker", "rm", "-f", REST], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        subprocess.run(["docker", "rm", "-f", PG], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        shutil.rmtree(tempdir, ignore_errors=True)


if __name__ == "__main__":
    main()
