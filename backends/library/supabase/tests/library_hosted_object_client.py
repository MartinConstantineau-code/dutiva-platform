#!/usr/bin/env python3
"""Core-hosted object-upload evidence against disposable local services.

Auth/PostgREST are the Supabase CLI's local stack. The storage/sync edge
handlers run from source beside a pinned S3-compatible object server, and a
loopback reverse proxy routes only Library's function paths there while the
real core uses one API origin. Nothing here is production or B2 evidence.
"""
import http.client
import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ROOT = Path(__file__).resolve().parents[4]
PROJECT = ROOT / "backends/library"
FUNCTIONS = PROJECT / "supabase/functions"
DENO = os.environ.get("DENO") or shutil.which("deno") or "/home/ubuntu/toolchain/deno/deno"
VGW_IMAGE = os.environ.get(
    "LIBRARY_E2E_S3_IMAGE",
    "versity/versitygw@sha256:6c597c8e9f7aa4ea25ebc1c414349949d1b385a08eac84705e1ec2a876bb8158",
)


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


def docker(args, check=True):
    return run(["docker", *args], check=check)


def wait_http(url, timeout=20):
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            urllib.request.urlopen(url, timeout=2)
            return
        except urllib.error.HTTPError:
            return
        except Exception:
            time.sleep(0.15)
    raise RuntimeError(f"service did not become ready: {url}")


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
    container = volume = None
    processes = []
    proxy = None
    try:
        status = status_or_none()
        if status is None:
            cli(["start"])
            started_stack = True
            status = status_or_none()
        if not status:
            raise RuntimeError("local Supabase status unavailable")
        cli(["db", "reset", "--yes"])

        suffix = f"{os.getpid()}-{int(time.time())}"
        object_port = free_port()
        storage_port = free_port()
        sync_port = free_port()
        container = f"library-object-client-{suffix}"
        volume = f"library-object-client-{suffix}"
        docker(["volume", "create", volume])
        docker([
            "run", "-d", "--name", container,
            "-p", f"127.0.0.1:{object_port}:7070",
            "-v", f"{volume}:/data", VGW_IMAGE,
            "--access", "localkey", "--secret", "localsecret", "--region", "ca-east-1",
            "posix", "/data",
        ])
        wait_http(f"http://127.0.0.1:{object_port}/")
        docker(["exec", container, "mkdir", "-p", "/data/library-live"])

        edge_env = os.environ.copy()
        edge_env.update({
            "SUPABASE_URL": status["API_URL"],
            "SUPABASE_SERVICE_ROLE_KEY": status["SERVICE_ROLE_KEY"],
            "SUPABASE_ANON_KEY": status["ANON_KEY"],
            "LIBRARY_S3_ENDPOINT": f"http://127.0.0.1:{object_port}",
            "LIBRARY_S3_BUCKET": "library-live",
            "LIBRARY_S3_REGION": "ca-east-1",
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
        if container:
            docker(["rm", "-f", container], check=False)
        if volume:
            docker(["volume", "rm", volume], check=False)
        if started_stack:
            cli(["stop"], check=False)


if __name__ == "__main__":
    main()
