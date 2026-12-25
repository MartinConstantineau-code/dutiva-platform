#!/usr/bin/env python3
"""Loopback integration harness for support-attachment-scan URL validation.

Runs the real edge module against disposable loopback PostgREST/storage and
scanner stand-ins. No real project, object, scanner or credential is used.
"""

import json
import os
from pathlib import Path
import queue
import re
import subprocess
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ROOT = Path(__file__).resolve().parents[4]
FUNCTIONS = ROOT / "backends/hr/supabase/functions"
INDEX = FUNCTIONS / "support-attachment-scan/index.ts"
HARNESS_INDEX = FUNCTIONS / f"support-attachment-scan/.scan-url-harness-{os.getpid()}.ts"
DENO = os.environ.get("DENO", "deno")

ROW_ID = "11111111-1111-4111-8111-111111111111"


class StubState:
    def __init__(self):
        self.scanner_hits = []
        self.storage_posts = 0


STATE = StubState()


def serve(handler):
    server = ThreadingHTTPServer(("127.0.0.1", 0), handler)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    return server


class SupabaseStub(BaseHTTPRequestHandler):
    def log_message(self, *_args):
        pass

    def send_json(self, value, status=200):
        body = json.dumps(value).encode()
        self.send_response(status)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path.startswith("/rest/v1/support_attachments"):
            return self.send_json([{
                "id": ROW_ID,
                "ticket_id": "22222222-2222-4222-8222-222222222222",
                "storage_path": "u/t/file.txt",
                "file_name": "file.txt",
                "mime_type": "text/plain",
                "size_bytes": 3,
                "scan_attempts": 0,
            }])
        self.send_json({"message": "unhandled"}, 404)

    def do_POST(self):
        length = int(self.headers.get("content-length", "0"))
        self.rfile.read(length)
        if self.path.startswith("/storage/v1/object/sign/"):
            STATE.storage_posts += 1
            return self.send_json({
                "signedURL": "/object/sign/support-attachments/u/t/file.txt?token=signed"
            })
        self.send_json({"message": "unhandled"}, 404)

    def do_PATCH(self):
        length = int(self.headers.get("content-length", "0"))
        self.rfile.read(length)
        if self.path.startswith("/rest/v1/support_attachments"):
            return self.send_json([{"id": ROW_ID}])
        self.send_json({"message": "unhandled"}, 404)


class ScannerStub(BaseHTTPRequestHandler):
    def log_message(self, *_args):
        pass

    def do_POST(self):
        length = int(self.headers.get("content-length", "0"))
        body = self.rfile.read(length).decode("utf-8", "replace")
        STATE.scanner_hits.append((self.path, self.headers.get("authorization"), body))
        self.send_response(200)
        self.send_header("content-type", "application/json")
        payload = json.dumps({"status": "clean"}).encode()
        self.send_header("content-length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)


def line_with_timeout(pipe, seconds=10):
    lines = queue.Queue()

    def read():
        lines.put(pipe.readline())

    thread = threading.Thread(target=read, daemon=True)
    thread.start()
    return lines.get(timeout=seconds)


def write_harness_index():
    source = INDEX.read_text(encoding="utf-8")
    original = "Deno.serve(async (req) => withCors(req, await handler(req), CORS))"
    replacement = (
        "Deno.serve({ hostname: '127.0.0.1', port: 0 }, "
        "async (req) => withCors(req, await handler(req), CORS))"
    )
    if original not in source:
        raise RuntimeError("support-attachment-scan serve shape changed")
    HARNESS_INDEX.write_text(source.replace(original, replacement), encoding="utf-8")


def start_edge(scan_url):
    env = os.environ.copy()
    env.update({
        "SUPABASE_URL": SUPABASE_URL,
        "SUPABASE_SERVICE_ROLE_KEY": "service",
        "SUPPORT_NOTIFY_SECRET": "",
        "SUPPORT_ATTACHMENT_SCAN_URL": scan_url,
        "SUPPORT_ATTACHMENT_SCAN_KEY": "scan-secret",
    })
    proc = subprocess.Popen(
        [DENO, "run", "--allow-env", "--allow-net", str(HARNESS_INDEX)],
        cwd=ROOT,
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    try:
        line = line_with_timeout(proc.stderr)
        match = re.search(r"http://127\.0\.0\.1:(\d+)/", line)
        if not match:
            raise RuntimeError(f"edge did not report its loopback port: {line!r}")
        return proc, int(match.group(1))
    except Exception:
        proc.kill()
        proc.communicate(timeout=5)
        raise


def post_edge(port):
    request = urllib.request.Request(
        f"http://127.0.0.1:{port}/",
        data=b"{}",
        headers={"authorization": "Bearer service", "content-type": "application/json"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(request, timeout=10) as response:
            return response.status, response.read().decode()
    except urllib.error.HTTPError as error:
        return error.code, error.read().decode()


def stop_edge(proc):
    proc.kill()
    proc.communicate(timeout=5)


def one_round(scan_url):
    STATE.scanner_hits.clear()
    STATE.storage_posts = 0
    proc, port = start_edge(scan_url)
    try:
        deadline = time.time() + 10
        status = None
        body = ""
        while time.time() < deadline:
            status, body = post_edge(port)
            if status is not None:
                break
            time.sleep(0.05)
        return status, body, list(STATE.scanner_hits), STATE.storage_posts
    finally:
        stop_edge(proc)


write_harness_index()
try:
    supabase = serve(SupabaseStub)
    scanner = serve(ScannerStub)
    SUPABASE_URL = f"http://127.0.0.1:{supabase.server_port}"
    scanner_url = f"http://127.0.0.1:{scanner.server_port}/scan"
    try:
        bad_status, bad_body, bad_hits, bad_storage = one_round(f"http://user@127.0.0.1:{scanner.server_port}/scan")
        if bad_status != 500 or "server_config" not in bad_body or bad_hits or bad_storage:
            raise SystemExit(
                "credentialed scanner URL was not refused before scanner/storage work: "
                f"status={bad_status} body={bad_body} hits={bad_hits} storage={bad_storage}"
            )

        good_status, good_body, good_hits, good_storage = one_round(scanner_url)
        if good_status != 200 or '"clean":1' not in good_body or len(good_hits) != 1 or good_storage != 1:
            raise SystemExit(
                "loopback scanner validation did not process the fixture exactly once: "
                f"status={good_status} body={good_body} hits={good_hits} storage={good_storage}"
            )
        path, authorization, body = good_hits[0]
        if path != "/scan" or authorization != "Bearer scan-secret" or "token=signed" not in body:
            raise SystemExit(f"scanner fixture request was not the expected authenticated scan: {good_hits}")
        print("ATTACHMENT SCAN URL HARNESS PASSED")
    finally:
        supabase.shutdown()
        scanner.shutdown()
finally:
    try:
        HARNESS_INDEX.unlink()
    except FileNotFoundError:
        pass
