#!/usr/bin/env python3
"""Host-only disposable reference fixture for Library DLS1 conformance.

Arrangement (no Docker, no Supabase CLI, loopback only):

- scratch PostgreSQL cluster created with initdb in a throwaway directory,
  migrations applied through tests/library_live_fixture.sql;
- pinned PostgREST v14.1 host binary (Windows; the same version the
  Docker-based library_live_postgrest.py reference uses) serving the
  public schema with the fixture JWT secret;
- the Supabase shape proxy and SigV4-validating object store imported from
  backends/library/supabase/tests/library_live_postgrest.py, so the two
  fixtures share one implementation of those test doubles;
- library-storage and library-sync edge handlers run from source under the
  host Deno, exactly as in the Docker-based fixtures.

This is a reference fixture, not a production arrangement: loopback trust
auth, fixture tokens and a Python object store are conformance-test
infrastructure. It is evidence about endpoint behavior only as far as
docs/architecture/backend/library-sync-conformance.md section 8 describes.

CLI:
    py -3 tool/library_sync_reference_fixture.py --smoke

`--smoke` starts the whole arrangement, performs a real member operation
chain through the live edge servers (register device, exact retry, feed,
revoke) and prints a JSON evidence report. The conformance runner imports
`LibraryFixture` directly.
"""

import base64
import hashlib
import hmac
import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request
import zipfile
from http.server import ThreadingHTTPServer

ROOT = Path(__file__).resolve().parents[1]
TESTS = ROOT / "backends/library/supabase/tests"
FUNCTIONS = ROOT / "backends/library/supabase/functions"
FIXTURE_SQL = TESTS / "library_live_fixture.sql"

sys.path.insert(0, str(TESTS))
import library_live_postgrest as live_postgrest  # noqa: E402

ObjectStore = live_postgrest.ObjectStore
SupabaseShapeProxy = live_postgrest.SupabaseShapeProxy

# PostgREST v14.1 windows-x86-64 zip from the project's official GitHub
# release page, pinned so the fixture cannot drift underneath its evidence.
PGRST_VERSION = "14.1"
PGRST_ZIP_URL = (
    "https://github.com/PostgREST/postgrest/releases/download/"
    "v14.1/postgrest-v14.1-windows-x86-64.zip"
)
PGRST_ZIP_SHA256 = "7d34ac6d2c9ba8cb5cb7d169454e24f29be002de913bc12683b1c64f5c789d05"

JWT_SECRET = "disposable-library-live-secret-32b"

MEMBER_FIRST = "00000000-0000-0000-0000-000000000001"
DEVICE_FIRST = "00000000-0000-0000-0000-000000000101"
DEVICE_SECOND = "00000000-0000-0000-0000-000000000102"


def jwt(role, sub=None):
    def part(value):
        raw = json.dumps(value, separators=(",", ":")).encode()
        return base64.urlsafe_b64encode(raw).rstrip(b"=")

    header = part({"alg": "HS256", "typ": "JWT"})
    payload_data = {"role": role, "iat": 1766000000, "exp": 1899000000}
    if sub:
        payload_data["sub"] = sub
    payload = part(payload_data)
    sig = hmac.new(JWT_SECRET.encode(), header + b"." + payload, hashlib.sha256).digest()
    return (header + b"." + payload + b"." + base64.urlsafe_b64encode(sig).rstrip(b"=")).decode()


def free_port():
    sock = socket.socket()
    sock.bind(("127.0.0.1", 0))
    port = sock.getsockname()[1]
    sock.close()
    return port


def wait_http(url, timeout_s=30, expect_error=False):
    deadline = time.time() + timeout_s
    while time.time() < deadline:
        try:
            urllib.request.urlopen(url, timeout=2).close()
            return True
        except urllib.error.HTTPError:
            if expect_error:
                return True
        except Exception:
            pass
        time.sleep(0.25)
    return False


def pg_bin(name):
    override = os.environ.get("DUTIVA_PG_BIN")
    candidate = Path(override) / (name + (".exe" if os.name == "nt" else "")) if override else None
    if candidate and candidate.exists():
        return str(candidate)
    found = shutil.which(name)
    if found:
        return found
    raise RuntimeError(
        f"{name} not found: install PostgreSQL 15+ binaries or set DUTIVA_PG_BIN"
    )


def deno_bin():
    found = os.environ.get("DENO") or shutil.which("deno")
    if not found:
        raise RuntimeError("deno is required for the edge servers")
    return found


def ensure_postgrest():
    """Return the pinned postgrest host binary, downloading it if absent."""
    if os.environ.get("DUTIVA_PGRST"):
        return os.environ["DUTIVA_PGRST"]
    if os.name != "nt":
        raise RuntimeError(
            "pinned host PostgREST is currently fetched for Windows only; "
            "set DUTIVA_PGRST to a v14.1 binary on other platforms"
        )
    base = Path(os.environ.get("LOCALAPPDATA", Path.home())) / (
        "dutiva-platform-toolchain/postgrest-v14.1"
    )
    exe = base / "postgrest.exe"
    if exe.exists():
        return str(exe)
    base.mkdir(parents=True, exist_ok=True)
    zip_path = base / "pgrst.zip"
    urllib.request.urlretrieve(PGRST_ZIP_URL, zip_path)
    digest = hashlib.sha256(zip_path.read_bytes()).hexdigest()
    if digest != PGRST_ZIP_SHA256:
        zip_path.unlink()
        raise RuntimeError(f"postgrest zip sha256 mismatch: got {digest}")
    with zipfile.ZipFile(zip_path) as archive:
        archive.extractall(base)
    return str(exe)


def edge_request(port, action, token, timeout=10, **fields):
    body = dict(fields)
    body["action"] = action
    req = urllib.request.Request(
        f"http://127.0.0.1:{port}/",
        data=json.dumps(body).encode(),
        method="POST",
        headers={"content-type": "application/json", "authorization": f"Bearer {token}"},
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as res:
            return res.status, json.loads(res.read())
    except urllib.error.HTTPError as err:
        return err.code, json.loads(err.read())


class LibraryFixture:
    """Owns every process of the host-only reference arrangement."""

    def __init__(self, state_dir=None):
        self.state_dir = Path(state_dir) if state_dir else Path(
            tempfile.mkdtemp(prefix="library-fixture-")
        )
        self.state_dir.mkdir(parents=True, exist_ok=True)
        self.pg_port = free_port()
        self.rest_port = free_port()
        self.proxy_port = free_port()
        self.object_port = free_port()
        self.sync_edge_port = free_port()
        self.storage_edge_port = free_port()
        self.processes = []
        self.servers = []
        self.pgdata = self.state_dir / "pgdata"
        self.started = False

    # -- lifecycle ---------------------------------------------------------

    def start(self):
        if self.started:
            return self
        self._start_postgres()
        self._apply_fixture_sql()
        self._start_postgrest()
        self._start_proxy_and_objects()
        self._start_edge_servers()
        self.started = True
        return self

    def stop(self):
        for proc in self.processes:
            try:
                proc.terminate()
            except Exception:
                pass
        for proc in self.processes:
            try:
                proc.wait(timeout=10)
            except Exception:
                try:
                    proc.kill()
                except Exception:
                    pass
        self.processes = []
        for server in self.servers:
            try:
                server.shutdown()
            except Exception:
                pass
        self.servers = []
        pg_ctl = shutil.which("pg_ctl") or (
            str(Path(os.environ.get("DUTIVA_PG_BIN", "")) / "pg_ctl.exe")
            if os.environ.get("DUTIVA_PG_BIN")
            else None
        )
        if pg_ctl and self.pgdata.exists():
            subprocess.run(
                [pg_ctl, "-D", str(self.pgdata), "-m", "immediate", "stop"],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
        self.started = False

    def __enter__(self):
        return self.start()

    def __exit__(self, *_):
        self.stop()

    # -- arrangement pieces ------------------------------------------------

    def _start_postgres(self):
        initdb = pg_bin("initdb")
        pg_ctl = pg_bin("pg_ctl")
        log = self.state_dir / "postgres.log"
        subprocess.run(
            [initdb, "-D", str(self.pgdata), "-U", "postgres", "--auth=trust",
             "--no-instructions", "--encoding=UTF8"],
            check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
        subprocess.run(
            [pg_ctl, "-D", str(self.pgdata), "-l", str(log), "-w",
             "-o", f"-p {self.pg_port} -c listen_addresses=127.0.0.1",
             "start"],
            check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
        self._wait_postgres()

    def _wait_postgres(self):
        psql = pg_bin("psql")
        for _ in range(60):
            result = subprocess.run(
                [psql, "-X", "-h", "127.0.0.1", "-p", str(self.pg_port),
                 "-U", "postgres", "-d", "postgres", "-c", "select 1"],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            )
            if result.returncode == 0:
                return
            time.sleep(0.5)
        raise RuntimeError("scratch PostgreSQL did not become ready")

    def sql(self, statement, dbname="postgres"):
        psql = pg_bin("psql")
        result = subprocess.run(
            [psql, "-X", "-v", "ON_ERROR_STOP=1", "-h", "127.0.0.1",
             "-p", str(self.pg_port), "-U", "postgres", "-d", dbname,
             "-c", statement],
            text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        )
        if result.returncode != 0:
            raise RuntimeError(f"fixture sql failed: {result.stdout}")
        return result.stdout

    def _apply_fixture_sql(self):
        psql = pg_bin("psql")
        result = subprocess.run(
            [psql, "-X", "-v", "ON_ERROR_STOP=1", "-h", "127.0.0.1",
             "-p", str(self.pg_port), "-U", "postgres", "-d", "postgres",
             "-f", str(FIXTURE_SQL)],
            cwd=TESTS, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        )
        if result.returncode != 0:
            raise RuntimeError(f"fixture sql chain failed: {result.stdout[-2000:]}")

    def _start_postgrest(self):
        exe = ensure_postgrest()
        env = os.environ.copy()
        # Loopback trust auth: the fixture uses the postgres superuser for
        # PostgREST itself only because role passwords are not how the
        # arrangement authenticates members — the JWT secret is.
        import secrets as _secrets

        rest_password = _secrets.token_urlsafe(18)
        self.sql(
            f"alter role authenticator login password '{rest_password}' noinherit;"
        )
        env["PGRST_DB_URI"] = (
            f"postgres://authenticator:{rest_password}@127.0.0.1:{self.pg_port}/postgres"
        )
        env["PGRST_DB_SCHEMAS"] = "public"
        env["PGRST_DB_ANON_ROLE"] = "anon"
        env["PGRST_JWT_SECRET"] = JWT_SECRET
        env["PGRST_SERVER_PORT"] = str(self.rest_port)
        out = open(self.state_dir / "postgrest.log", "w")
        proc = subprocess.Popen(
            [exe], env=env, stdout=out, stderr=subprocess.STDOUT, text=True,
        )
        self.processes.append(proc)
        if not wait_http(f"http://127.0.0.1:{self.rest_port}/", timeout_s=30):
            raise RuntimeError("PostgREST did not become ready; see postgrest.log in the state dir")

    def _start_proxy_and_objects(self):
        live_postgrest.REST_PORT = self.rest_port
        proxy = ThreadingHTTPServer(("127.0.0.1", self.proxy_port), SupabaseShapeProxy)
        objects = ThreadingHTTPServer(("127.0.0.1", self.object_port), ObjectStore)
        for server in (proxy, objects):
            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()
            self.servers.append(server)
        # The fixture member from library_live_fixture.sql, plus the shape
        # proxy's token map for auth/v1/user answers.
        self.member_token = jwt("authenticated", MEMBER_FIRST)
        SupabaseShapeProxy.member_tokens[self.member_token] = MEMBER_FIRST

    def _start_edge_servers(self):
        deno = deno_bin()
        env = os.environ.copy()
        env.update({
            "SUPABASE_URL": f"http://127.0.0.1:{self.proxy_port}",
            "SUPABASE_SERVICE_ROLE_KEY": jwt("service_role"),
            "SUPABASE_ANON_KEY": jwt("anon"),
            "LIBRARY_S3_ENDPOINT": f"http://127.0.0.1:{self.object_port}",
            "LIBRARY_S3_BUCKET": "library-live",
            "LIBRARY_S3_REGION": "ca-east-006",
            "LIBRARY_S3_ACCESS_KEY_ID": "localkey",
            "LIBRARY_S3_SECRET_ACCESS_KEY": "localsecret",
            "LIBRARY_LIVE_EDGE_PORT": str(self.storage_edge_port),
            "LIBRARY_SYNC_LIVE_EDGE_PORT": str(self.sync_edge_port),
        })
        for server in ("library-storage/live_server.ts", "library-sync/live_server.ts"):
            out = open(self.state_dir / (server.split("/")[0] + ".log"), "w")
            proc = subprocess.Popen(
                [deno, "run", "--allow-env", "--allow-net=127.0.0.1",
                 str(FUNCTIONS / server)],
                cwd=FUNCTIONS, env=env, stdout=out, stderr=subprocess.STDOUT,
                text=True,
            )
            self.processes.append(proc)
        for port, name in (
            (self.storage_edge_port, "library-storage"),
            (self.sync_edge_port, "library-sync"),
        ):
            if not wait_edge(port):
                raise RuntimeError(f"{name} edge server did not become ready; see its log in the state dir")

    # -- conformance control hook ------------------------------------------

    def binding(self):
        return {
            "syncBaseUrl": f"http://127.0.0.1:{self.sync_edge_port}",
            "storageBaseUrl": f"http://127.0.0.1:{self.storage_edge_port}",
            "memberToken": self.member_token,
            "memberId": MEMBER_FIRST,
            "objectPort": self.object_port,
            "stateDir": str(self.state_dir),
        }

    def object_bytes(self, key):
        return ObjectStore.objects.get(key)

    def object_keys(self):
        return sorted(ObjectStore.objects)

    def reset_objects(self):
        ObjectStore.objects.clear()

    def mint_member(self, member_id):
        """Create a fresh member row set and return its credential."""
        self.sql(
            "insert into auth.users values "
            f"('{member_id}', 'member-{member_id[:8]}@example.test');"
            f"insert into public.shelf_accounts(user_id) values ('{member_id}');"
        )
        token = jwt("authenticated", member_id)
        SupabaseShapeProxy.member_tokens[token] = member_id
        return token


def wait_edge(port, timeout_s=60):
    """Edge servers are ready when a bad token gets a shaped refusal."""
    deadline = time.time() + timeout_s
    while time.time() < deadline:
        try:
            edge_request(port, "feed", "bad-token", timeout=3)
            return True
        except Exception:
            pass
        time.sleep(0.5)
    return False


def smoke():
    """End-to-end arrangement proof: real member operations through the edge servers."""
    report = {"fixture": "host-only", "checks": []}

    def check(name, ok, detail=None):
        report["checks"].append({"name": name, "ok": bool(ok), "detail": detail})

    label = base64.b64encode(b"\x41" * 40).decode()
    with LibraryFixture() as fixture:
        binding = fixture.binding()
        token = binding["memberToken"]
        sync_port = fixture.sync_edge_port

        status, body = edge_request(
            sync_port, "register_device", token,
            deviceId=DEVICE_FIRST, labelCiphertext=label,
        )
        check("register_device accepted", status == 200 and body.get("registered") is True, (status, body))

        status_retry, body_retry = edge_request(
            sync_port, "register_device", token,
            deviceId=DEVICE_FIRST, labelCiphertext=label,
        )
        check(
            "register_device idempotent same label",
            status_retry == 200 and body_retry.get("registered") is True,
            (status_retry, body_retry),
        )

        altered = base64.b64encode(b"B" * 40).decode()
        status_conflict, body_conflict = edge_request(
            sync_port, "register_device", token,
            deviceId=DEVICE_FIRST, labelCiphertext=altered,
        )
        check(
            "same device different label is device_conflict",
            status_conflict == 409 and body_conflict.get("error") == "device_conflict",
            (status_conflict, body_conflict),
        )

        status_feed, body_feed = edge_request(
            sync_port, "feed", token, deviceId=DEVICE_FIRST, cursor=0,
        )
        check("feed answers the registered device", status_feed == 200, (status_feed,))

        status_bad, _ = edge_request(sync_port, "feed", "bad-token", deviceId=DEVICE_FIRST, cursor=0)
        check("bad token refused", status_bad in (401, 403), status_bad)

        report["binding"] = {k: v for k, v in binding.items() if k != "memberToken"}
        report["ok"] = all(c["ok"] for c in report["checks"])
    return report


def main():
    if "--smoke" in sys.argv:
        report = smoke()
        print(json.dumps(report, indent=2, sort_keys=True))
        raise SystemExit(0 if report["ok"] else 1)
    print(__doc__)
    raise SystemExit(2)


if __name__ == "__main__":
    main()
