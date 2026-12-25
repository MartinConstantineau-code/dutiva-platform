#!/usr/bin/env python3
"""Core-hosted object-upload evidence against disposable local services.

Auth/PostgREST are the Supabase CLI's local stack. The storage/sync edge
handlers run from source beside the disposable SigV4-validating flat object
server, and a loopback reverse proxy routes only Library's function paths
there while the real core uses one API origin. The object namespace must be
flat like S3/B2: a canonical chunk object key and a rewrite generation beneath
its textual prefix can coexist, something filesystem-backed emulation cannot
represent. Nothing here is production or B2 evidence.
"""
import http.client
import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from library_live_postgrest import ObjectStore

ROOT = Path(__file__).resolve().parents[4]
PROJECT = ROOT / "backends/library"
FUNCTIONS = PROJECT / "supabase/functions"
DENO = os.environ.get("DENO") or shutil.which("deno") or "/home/ubuntu/toolchain/deno/deno"


def free_port():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


def run(args, cwd=None, env=None, check=True):
    result = subprocess.run(
        args, cwd=cwd, env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
    )
    if check and result.returncode != 0:
        raise RuntimeError(f"{' '.join(map(str, args))} failed\n{result.stdout}")
    return result


def cli(args, check=True):
    env = os.environ.copy()
    env["PATH"] = "/home/ubuntu/.nvm/versions/node/v24.22.3/bin" + os.pathsep + env.get("PATH", "")
    supabase = os.environ.get("SUPABASE_CLI") or shutil.which("supabase") or (
        "/home/ubuntu/toolchain/supabase-cli/node_modules/@supabase/cli-linux-x64/bin/supabase"
    )
    return run([supabase, *args], cwd=PROJECT, env=env, check=check)


def status_or_none():
    result = cli(["status", "-o", "json"], check=False)
    if result.returncode != 0:
        return None
    try:
        return json.loads(result.stdout)
    except json.JSONDecodeError:
        return None


def edge_probe(port):
    body = json.dumps({"action": "open_upload", "deviceId": "00000000-0000-0000-0000-000000000000"}).encode()
    req = urllib.request.Request(
        f"http://127.0.0.1:{port}/", data=body, method="POST",
        headers={"content-type": "application/json", "authorization": "Bearer bad"},
    )
    deadline = time.time() + 20
    while time.time() < deadline:
        try:
            urllib.request.urlopen(req, timeout=2)
            return
        except urllib.error.HTTPError as err:
            if err.code in {400, 401, 403}:
                return
        except Exception:
            pass
        time.sleep(0.15)
    raise RuntimeError(f"edge server did not become ready on {port}")


class Proxy:
    def __init__(self, api_url, storage_port, sync_port):
        parsed = urllib.parse.urlsplit(api_url)
        self.api_host = parsed.hostname
        self.api_port = parsed.port or 80
        self.storage_port = storage_port
        self.sync_port = sync_port
        self.port = free_port()
        outer = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *_args):
                return

            def _proxy(self):
                length = int(self.headers.get("content-length") or 0)
                body = self.rfile.read(length) if length else None
                path = self.path
                if path.startswith("/functions/v1/library-storage"):
                    host, port = "127.0.0.1", outer.storage_port
                elif path.startswith("/functions/v1/library-sync"):
                    host, port = "127.0.0.1", outer.sync_port
                else:
                    host, port = outer.api_host, outer.api_port
                headers = {
                    key: value for key, value in self.headers.items()
                    if key.lower() not in {"host", "content-length", "connection"}
                }
                conn = http.client.HTTPConnection(host, port, timeout=20)
                try:
                    conn.request(self.command, path, body=body, headers=headers)
                    response = conn.getresponse()
                    payload = response.read()
                    self.send_response(response.status)
                    for key, value in response.getheaders():
                        if key.lower() not in {"connection", "transfer-encoding", "content-length"}:
                            self.send_header(key, value)
                    self.send_header("content-length", str(len(payload)))
                    self.end_headers()
                    if self.command != "HEAD":
                        self.wfile.write(payload)
                finally:
                    conn.close()

            do_GET = _proxy
            do_POST = _proxy
            do_PUT = _proxy
            do_DELETE = _proxy
            do_HEAD = _proxy
            do_OPTIONS = _proxy

        self.server = ThreadingHTTPServer(("127.0.0.1", self.port), Handler)
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)

    def start(self):
        self.thread.start()
        return f"http://127.0.0.1:{self.port}"

    def close(self):
        self.server.shutdown()
        self.server.server_close()


def main():
    started_stack = False
    processes = []
    proxy = None
    objects = None
    try:
        status = status_or_none()
        if status is None:
            cli(["start"])
            started_stack = True
            status = status_or_none()
        if not status:
            raise RuntimeError("local Supabase status unavailable")
        cli(["db", "reset", "--yes"])

        object_port = free_port()
        storage_port = free_port()
        sync_port = free_port()
        ObjectStore.objects.clear()
        objects = ThreadingHTTPServer(("127.0.0.1", object_port), ObjectStore)
        object_thread = threading.Thread(target=objects.serve_forever, daemon=True)
        object_thread.start()

        edge_env = os.environ.copy()
        edge_env.update({
            "SUPABASE_URL": status["API_URL"],
            "SUPABASE_SERVICE_ROLE_KEY": status["SERVICE_ROLE_KEY"],
            "SUPABASE_ANON_KEY": status["ANON_KEY"],
            "LIBRARY_S3_ENDPOINT": f"http://127.0.0.1:{object_port}",
            "LIBRARY_S3_BUCKET": "library-live",
            "LIBRARY_S3_REGION": "ca-east-006",
            "LIBRARY_S3_ACCESS_KEY_ID": "localkey",
            "LIBRARY_S3_SECRET_ACCESS_KEY": "localsecret",
            "LIBRARY_LIVE_EDGE_PORT": str(storage_port),
            "LIBRARY_SYNC_LIVE_EDGE_PORT": str(sync_port),
        })
        for name, source in (
            ("storage", "library-storage/live_server.ts"),
            ("sync", "library-sync/live_server.ts"),
        ):
            processes.append(subprocess.Popen([
                DENO, "run", "--allow-env", "--allow-net=127.0.0.1", str(FUNCTIONS / source),
            ], cwd=FUNCTIONS, env=edge_env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True))
        edge_probe(storage_port)
        edge_probe(sync_port)

        proxy = Proxy(status["API_URL"], storage_port, sync_port)
        proxy_url = proxy.start()
        env = os.environ.copy()
        env.update({
            "LIBRARY_PROXY_API_URL": proxy_url,
            "LIBRARY_AUTH_API_URL": status["API_URL"],
            "LIBRARY_AUTH_ANON_KEY": status["ANON_KEY"],
            "LIBRARY_AUTH_MAILPIT_URL": status.get("MAILPIT_URL", "http://127.0.0.1:54324"),
            "LIBRARY_AUTH_DB_URL": status["DB_URL"],
        })
        cargo = shutil.which("cargo") or "/home/ubuntu/.cargo/bin/cargo"
        result = run([
            cargo, "test", "-q", "-p", "dutiva-core", "--no-default-features",
            "--features", "library", "library_hosted_object_upload_against_local_supabase",
            "--", "--ignored", "--nocapture",
        ], cwd=ROOT, env=env, check=False)
        if result.returncode != 0:
            raise RuntimeError(f"core hosted object-upload validation failed\n{result.stdout}")
        print("LIBRARY HOSTED OBJECT CLIENT PASSED")
    finally:
        if proxy:
            proxy.close()
        for process in processes:
            if process.poll() is None:
                process.terminate()
        for process in processes:
            try:
                process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                process.kill()
        if objects:
            objects.shutdown()
            objects.server_close()
        if started_stack:
            cli(["stop"], check=False)


if __name__ == "__main__":
    main()
