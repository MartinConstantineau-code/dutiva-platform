#!/usr/bin/env python3
"""Disposable PostgreSQL/PostgREST evidence for complete Sentinel invitation paging."""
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
PG = "dutiva-sentinel-invitation-pg"
REST = "dutiva-sentinel-invitation-rest"


def main():
    subprocess.run(["docker", "rm", "-f", PG], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    subprocess.run(["docker", "rm", "-f", REST], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    proxy = None
    tempdir = Path(tempfile.mkdtemp(prefix="sentinel-invitation-paging-"))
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
        for _ in range(60):
            try:
                urllib.request.urlopen(f"http://127.0.0.1:{live.REST_PORT}/", timeout=1).close()
                break
            except urllib.error.HTTPError:
                break
            except Exception:
                time.sleep(0.5)
        else:
            logs = subprocess.run(
                ["docker", "logs", REST], text=True,
                stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            ).stdout
            raise RuntimeError(f"PostgREST did not become ready\n{logs}")

        proxy = ThreadingHTTPServer(("127.0.0.1", live.PROXY_PORT), live.SupabaseShapeProxy)
        threading.Thread(target=proxy.serve_forever, daemon=True).start()
        test_env = os.environ.copy()
        test_env.update({
            "SENTINEL_LIVE_API_URL": f"http://127.0.0.1:{live.PROXY_PORT}",
            "SENTINEL_LIVE_ANON_KEY": "disposable-anon-key",
            "SENTINEL_LIVE_ACCESS_TOKEN": live.member_jwt(),
            "SENTINEL_LIVE_USER_ID": live.USER,
            "SENTINEL_LIVE_DB": str(tempdir / "sentinel-invitations.db"),
        })
        out = live.cargo_test("sentinel_live_open_invitation_paging", test_env)
        print(out, end="")
        if "SENTINEL_LIVE_OPEN_INVITATION_PAGING_PASSED" not in out:
            raise RuntimeError("live core completion marker absent")
        print("SENTINEL INVITATION PAGING POSTGREST PASSED")
    finally:
        if proxy is not None:
            proxy.shutdown()
            proxy.server_close()
        subprocess.run(["docker", "rm", "-f", REST], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        subprocess.run(["docker", "rm", "-f", PG], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        shutil.rmtree(tempdir, ignore_errors=True)


if __name__ == "__main__":
    main()
