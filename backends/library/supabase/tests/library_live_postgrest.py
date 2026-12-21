#!/usr/bin/env python3
"""Disposable PostgreSQL + PostgREST integration evidence for library-storage."""
import base64
import hashlib
import hmac
import json
import os
import subprocess
import time
import urllib.request
import urllib.parse
import shutil
import random
import secrets
import tempfile
import http.client
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import threading
from datetime import datetime, timedelta, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[4]
PG = "dutiva-library-live-pg"
REST = "dutiva-library-live-rest"
JWT_SECRET = "disposable-library-live-secret-32b"
REST_PORT = 43187
PROXY_PORT = 43188
OBJECT_PORT = 43190
EDGE_PORT = 43189
SYNC_EDGE_PORT = 43191
SWEEP_EDGE_PORT = 43192
SWEEP_SECRET = "library-live-sweep-secret"
DEVICE_FIRST = "00000000-0000-0000-0000-000000000101"
DEVICE_SECOND = "00000000-0000-0000-0000-000000000102"
DEVICE_LABEL = base64.b64encode(b"\x41" * 40).decode()
DENO = os.environ.get("DENO") or shutil.which("deno") or "/home/ubuntu/toolchain/deno/deno"


class SupabaseShapeProxy(BaseHTTPRequestHandler):
    """Local test-only `/rest/v1` adapter in front of bare PostgREST."""

    member_tokens = {}

    def do_POST(self):
        self.forward()

    def do_GET(self):
        if self.path.startswith("/auth/v1/user"):
            self.auth_user()
            return
        self.forward()

    def do_HEAD(self):
        self.forward()

    def auth_user(self):
        token = (self.headers.get("authorization") or "").removeprefix("Bearer ")
        if token not in self.member_tokens:
            payload = json.dumps({"message": "invalid JWT"}).encode()
            self.send_response(401)
        else:
            payload = json.dumps({
                "id": self.member_tokens[token],
                "aud": "authenticated",
                "role": "authenticated",
                "email": "live@example.test",
            }).encode()
            self.send_response(200)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def forward(self):
        length = int(self.headers.get("content-length") or "0")
        body = self.rfile.read(length) if length else None
        path = self.path
        if path.startswith("/rest/v1"):
            path = path[len("/rest/v1"):] or "/"
        req = urllib.request.Request(
            f"http://127.0.0.1:{REST_PORT}{path}",
            data=body,
            method=self.command,
        )
        for name, value in self.headers.items():
            if name.lower() not in {"host", "content-length", "connection"}:
                req.add_header(name, value)
        try:
            with urllib.request.urlopen(req, timeout=10) as upstream:
                payload = upstream.read()
                self.send_response(upstream.status)
                for name, value in upstream.headers.items():
                    if name.lower() not in {"connection", "transfer-encoding", "content-length"}:
                        self.send_header(name, value)
                self.send_header("content-length", str(len(payload)))
                self.end_headers()
                if self.command != "HEAD":
                    self.wfile.write(payload)
        except urllib.error.HTTPError as upstream:
            payload = upstream.read()
            self.send_response(upstream.code)
            for name, value in upstream.headers.items():
                if name.lower() not in {"connection", "transfer-encoding", "content-length"}:
                    self.send_header(name, value)
            self.send_header("content-length", str(len(payload)))
            self.end_headers()
            if self.command != "HEAD":
                self.wfile.write(payload)

    def log_message(self, fmt, *args):
        return



class ObjectStore(BaseHTTPRequestHandler):
    """Small local SigV4-validating S3 subset used only by this disposable test.

    It implements exactly PUT/GET/HEAD/DELETE object operations needed by the
    endpoint. It is not evidence about Backblaze B2 or Canada-region behavior.
    """

    objects = {}
    cut_once = set()
    access_key = "localkey"
    secret_key = "localsecret"
    region = "ca-east-006"

    @staticmethod
    def aws_quote(value):
        return urllib.parse.quote(value, safe="~-._")

    def signing_key(self, date):
        def sign(key, value):
            return hmac.new(key, value.encode(), hashlib.sha256).digest()
        key = sign(("AWS4" + self.secret_key).encode(), date)
        key = sign(key, self.region)
        key = sign(key, "s3")
        return sign(key, "aws4_request")

    def authorized(self):
        split = urllib.parse.urlsplit(self.path)
        pairs = urllib.parse.parse_qsl(split.query, keep_blank_values=True)
        query = dict(pairs)
        signature = query.pop("X-Amz-Signature", None)
        required = {
            "X-Amz-Algorithm", "X-Amz-Credential", "X-Amz-Date", "X-Amz-Expires",
            "X-Amz-SignedHeaders",
        }
        if not signature or set(query) != required:
            return False
        if query["X-Amz-Algorithm"] != "AWS4-HMAC-SHA256" or query["X-Amz-SignedHeaders"] != "host":
            return False
        credential = query["X-Amz-Credential"].split("/")
        if len(credential) != 5 or credential[0] != self.access_key or credential[2] != self.region:
            return False
        if credential[3] != "s3" or credential[4] != "aws4_request" or credential[1] != query["X-Amz-Date"][:8]:
            return False
        try:
            signed_at = datetime.strptime(query["X-Amz-Date"], "%Y%m%dT%H%M%SZ").replace(tzinfo=timezone.utc)
            expires = int(query["X-Amz-Expires"])
        except (ValueError, TypeError):
            return False
        now = datetime.now(timezone.utc)
        if expires < 1 or now < signed_at - timedelta(minutes=5) or now > signed_at + timedelta(seconds=expires):
            return False
        canonical_query = "&".join(
            f"{self.aws_quote(k)}={self.aws_quote(v)}" for k, v in sorted(query.items())
        )
        host = self.headers.get("host", "").strip().lower()
        canonical = "\n".join([
            self.command,
            split.path,
            canonical_query,
            f"host:{host}",
            "",
            "host",
            "UNSIGNED-PAYLOAD",
        ])
        scope = "/".join(credential[1:])
        string_to_sign = "\n".join([
            "AWS4-HMAC-SHA256",
            query["X-Amz-Date"],
            scope,
            hashlib.sha256(canonical.encode()).hexdigest(),
        ])
        expected = hmac.new(
            self.signing_key(credential[1]), string_to_sign.encode(), hashlib.sha256,
        ).hexdigest()
        return hmac.compare_digest(expected, signature)

    def object_path(self):
        return self.path.split("?", 1)[0]

    def refuse(self):
        payload = b"SignatureDoesNotMatch"
        self.send_response(403)
        self.send_header("content-length", str(len(payload)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(payload)

    def do_PUT(self):
        if not self.authorized():
            self.rfile.read(int(self.headers.get("content-length") or "0"))
            self.refuse()
            return
        length = int(self.headers.get("content-length") or "0")
        key = self.object_path()
        if key in self.cut_once and self.headers.get("x-test-cut-once") == "1":
            self.cut_once.remove(key)
            self.rfile.read(min(length, 4096))
            self.close_connection = True
            self.connection.close()
            return
        self.objects[key] = self.rfile.read(length)
        self.send_response(200)
        self.send_header("content-length", "0")
        self.end_headers()

    def do_GET(self):
        if not self.authorized():
            self.refuse()
            return
        payload = self.objects.get(self.object_path())
        if payload is None:
            self.send_response(404)
            payload = b""
        else:
            self.send_response(200)
        self.send_header("content-length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def do_HEAD(self):
        if not self.authorized():
            self.refuse()
            return
        payload = self.objects.get(self.object_path())
        if payload is None:
            self.send_response(404)
            size = 0
        else:
            self.send_response(200)
            size = len(payload)
        self.send_header("content-length", str(size))
        self.end_headers()

    def do_DELETE(self):
        if not self.authorized():
            self.refuse()
            return
        existed = self.objects.pop(self.object_path(), None) is not None
        self.send_response(204 if existed else 404)
        self.send_header("content-length", "0")
        self.end_headers()

    def log_message(self, fmt, *args):
        return


def edge_request(action, token, port=EDGE_PORT, **fields):
    body = dict(fields)
    body["action"] = action
    if action != "register_device":
        body.setdefault("deviceId", DEVICE_FIRST)
    req = urllib.request.Request(
        f"http://127.0.0.1:{port}/",
        data=json.dumps(body).encode(),
        method="POST",
        headers={"content-type": "application/json", "authorization": f"Bearer {token}"},
    )
    try:
        with urllib.request.urlopen(req, timeout=10) as res:
            return res.status, json.loads(res.read())
    except urllib.error.HTTPError as err:
        return err.code, json.loads(err.read())


def rest_get(path, token):
    req = urllib.request.Request(
        f"http://127.0.0.1:{PROXY_PORT}/rest/v1/{path}",
        headers={"authorization": f"Bearer {token}", "apikey": token},
    )
    with urllib.request.urlopen(req, timeout=10) as res:
        return json.loads(res.read())


def sweep_request(port=SWEEP_EDGE_PORT, secret=SWEEP_SECRET, **fields):
    payload = json.dumps(fields).encode()
    req = urllib.request.Request(
        f"http://127.0.0.1:{port}",
        data=payload,
        method="POST",
        headers={"content-type": "application/json", **({"x-library-sweep": secret} if secret else {})},
    )
    try:
        with urllib.request.urlopen(req, timeout=10) as response:
            return response.status, json.loads(response.read())
    except urllib.error.HTTPError as error:
        return error.code, json.loads(error.read())


def psql_execute(port, sql):
    env = os.environ.copy()
    env["PGPASSWORD"] = "test"
    subprocess.check_call([
        "psql", "-X", "-v", "ON_ERROR_STOP=1", "-h", "127.0.0.1", "-p", str(port),
        "-U", "postgres", "-d", "postgres", "-c", sql,
    ], env=env, stdout=subprocess.DEVNULL)


def object_request(method, url, payload=None, headers=None):
    req = urllib.request.Request(url, data=payload, method=method)
    for name, value in (headers or {}).items():
        req.add_header(name, value)
    try:
        with urllib.request.urlopen(req, timeout=10) as res:
            return res.status, res.read(), dict(res.headers)
    except urllib.error.HTTPError as err:
        return err.code, err.read(), dict(err.headers)


def run(cmd, **kwargs):
    return subprocess.run(cmd, check=True, text=True, **kwargs)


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


def docker(*args, **kwargs):
    return run(["docker", *args], **kwargs)


def psql(port, sql):
    env = os.environ.copy()
    env["PGPASSWORD"] = "test"
    run([
        "psql", "-X", "-v", "ON_ERROR_STOP=1", "-h", "127.0.0.1", "-p", str(port),
        "-U", "postgres", "-d", "postgres", "-c", sql,
    ], env=env, stdout=subprocess.DEVNULL)


def psql_scalar(port, sql):
    env = os.environ.copy()
    env["PGPASSWORD"] = "test"
    return subprocess.check_output([
        "psql", "-X", "-A", "-t", "-v", "ON_ERROR_STOP=1", "-h", "127.0.0.1", "-p", str(port),
        "-U", "postgres", "-d", "postgres", "-c", sql,
    ], env=env, text=True).strip()


def crypto_fixture():
    """Build a real shelf@2 ciphertext fixture with the core's format code."""
    tempdir = Path(tempfile.mkdtemp(prefix="library-live-e2e-"))
    try:
        source = tempdir / "sample book.txt"
        randomness = random.Random(20261217)
        source.write_text(
            "\n".join(
                f"{line:06d} {randomness.randbytes(48).hex()}"
                for line in range(4200)
            )
        )
        packed = tempdir / "packed"
        cargo = shutil.which("cargo") or "/home/ubuntu/.cargo/bin/cargo"
        result = subprocess.run([
            cargo, "run", "-q", "-p", "dutiva-core", "--features", "library",
            "--example", "library-hosted-e2e-crypto", "--", "pack", str(source), str(packed),
        ], cwd=ROOT, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        if result.returncode != 0 or "CRYPTO PACK PASSED" not in result.stdout:
            raise RuntimeError(f"crypto fixture packing failed\n{result.stdout}")
        fixture = json.loads((packed / "fixture.json").read_text())
        return tempdir, source, packed, fixture
    except Exception:
        shutil.rmtree(tempdir, ignore_errors=True)
        raise


def main():
    crypto_temp, source_path, packed_path, fixture = crypto_fixture()
    subprocess.run(["docker", "rm", "-f", PG], stderr=subprocess.DEVNULL, stdout=subprocess.DEVNULL)
    subprocess.run(["docker", "rm", "-f", REST], stderr=subprocess.DEVNULL, stdout=subprocess.DEVNULL)
    try:
        docker("run", "--rm", "-d", "--name", PG, "-e", "POSTGRES_PASSWORD=test",
               "-p", "127.0.0.1::5432", "postgres:18", stdout=subprocess.DEVNULL)
        consecutive_ready = 0
        for _ in range(80):
            ready = subprocess.run(["docker", "exec", PG, "pg_isready", "-U", "postgres"],
                                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            # The image's bootstrap server accepts connections briefly, shuts
            # down, and then starts the real server. Require repeated answers.
            consecutive_ready = consecutive_ready + 1 if ready.returncode == 0 else 0
            if consecutive_ready >= 4:
                break
            time.sleep(0.5)
        else:
            raise RuntimeError("PostgreSQL did not become ready")
        port_line = subprocess.check_output(["docker", "port", PG, "5432/tcp"], text=True).strip().splitlines()[0]
        pg_port = int(port_line.rsplit(":", 1)[1])
        env = os.environ.copy()
        env["PGPASSWORD"] = "test"
        run([
            "psql", "-X", "-v", "ON_ERROR_STOP=1", "-h", "127.0.0.1", "-p", str(pg_port),
            "-U", "postgres", "-d", "postgres",
            "-f", str(ROOT / "backends/library/supabase/tests/library_live_fixture.sql"),
        ], cwd=ROOT / "backends/library/supabase/tests", env=env, stdout=subprocess.DEVNULL)

        rest_password = secrets.token_urlsafe(18)
        psql(pg_port, f"alter role authenticator login password '{rest_password}' noinherit;")

        rest_uri = (
            "postgres://authenticator"
            f":{rest_password}@127.0.0.1:{pg_port}/postgres"
        )

        docker(
            "run", "--rm", "-d", "--name", REST, "--network", "host",
            "-e", f"PGRST_DB_URI={rest_uri}",
            "-e", "PGRST_DB_SCHEMAS=public",
            "-e", "PGRST_DB_ANON_ROLE=anon",
            "-e", f"PGRST_JWT_SECRET={JWT_SECRET}",
            "-e", f"PGRST_SERVER_PORT={REST_PORT}",
            "postgrest/postgrest:v14.1",
            stdout=subprocess.DEVNULL,
        )
        for _ in range(40):
            try:
                urllib.request.urlopen(f"http://127.0.0.1:{REST_PORT}/", timeout=1).close()
                break
            except Exception:
                time.sleep(0.5)
        else:
            logs = subprocess.run(["docker", "logs", REST], text=True, stdout=subprocess.PIPE,
                                  stderr=subprocess.STDOUT).stdout
            raise RuntimeError(f"PostgREST did not become ready\n{logs}")

        test_env = os.environ.copy()
        proxy = ThreadingHTTPServer(("127.0.0.1", PROXY_PORT), SupabaseShapeProxy)
        thread = threading.Thread(target=proxy.serve_forever, daemon=True)
        thread.start()

        test_env["LIVE_SUPABASE_URL"] = f"http://127.0.0.1:{PROXY_PORT}"
        test_env["LIVE_SERVICE_JWT"] = jwt("service_role")
        result = subprocess.run([
            DENO, "run", "--allow-env", "--allow-net=127.0.0.1",
            str(ROOT / "backends/library/supabase/functions/library-storage/live_backend_check.ts"),
        ], cwd=ROOT / "backends/library/supabase/functions", env=test_env, text=True,
           stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        print(result.stdout, end="")
        if result.returncode != 0:
            raise RuntimeError(f"live backend check failed with {result.returncode}")
        if "LIVE BACKEND POSTGREST PASSED" not in result.stdout:
            raise RuntimeError("live backend completion marker absent")

        member = jwt("authenticated", "00000000-0000-0000-0000-000000000001")
        SupabaseShapeProxy.member_tokens[member] = "00000000-0000-0000-0000-000000000001"
        objects = ThreadingHTTPServer(("127.0.0.1", OBJECT_PORT), ObjectStore)
        object_thread = threading.Thread(target=objects.serve_forever, daemon=True)
        object_thread.start()
        delete_chunk = "c" * 64
        delete_key = f"/library-live/owner/00000000-0000-0000-0000-000000000001/chunks/{delete_chunk}"
        ObjectStore.objects[delete_key] = b"x" * 100
        backend_chunk_a = "a" * 64
        backend_chunk_b = "b" * 64
        owner_root = "/library-live/owner/00000000-0000-0000-0000-000000000001/chunks/"
        ObjectStore.objects[owner_root + backend_chunk_a] = b"a" * 100
        ObjectStore.objects[owner_root + backend_chunk_b] = b"b" * 200

        edge_env = test_env.copy()
        edge_env.update({
            "SUPABASE_URL": f"http://127.0.0.1:{PROXY_PORT}",
            "SUPABASE_SERVICE_ROLE_KEY": jwt("service_role"),
            "SUPABASE_ANON_KEY": jwt("anon"),
            "LIBRARY_S3_ENDPOINT": f"http://127.0.0.1:{OBJECT_PORT}",
            "LIBRARY_S3_BUCKET": "library-live",
            "LIBRARY_S3_REGION": "ca-east-006",
            "LIBRARY_S3_ACCESS_KEY_ID": "localkey",
            "LIBRARY_S3_SECRET_ACCESS_KEY": "localsecret",
            "LIBRARY_LIVE_EDGE_PORT": str(EDGE_PORT),
            "LIBRARY_SWEEP_SECRET": SWEEP_SECRET,
            "LIBRARY_SWEEP_LIVE_EDGE_PORT": str(SWEEP_EDGE_PORT),
        })
        edge = subprocess.Popen([
            DENO, "run", "--allow-env", "--allow-net=127.0.0.1",
            str(ROOT / "backends/library/supabase/functions/library-storage/live_server.ts"),
        ], cwd=ROOT / "backends/library/supabase/functions", env=edge_env,
           stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        sync_edge = subprocess.Popen([
            DENO, "run", "--allow-env", "--allow-net=127.0.0.1",
            str(ROOT / "backends/library/supabase/functions/library-sync/live_server.ts"),
        ], cwd=ROOT / "backends/library/supabase/functions", env=edge_env,
           stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        sweep_edge = subprocess.Popen([
            DENO, "run", "--allow-env", "--allow-net=127.0.0.1",
            str(ROOT / "backends/library/supabase/functions/library-sweep/live_server.ts"),
        ], cwd=ROOT / "backends/library/supabase/functions", env=edge_env,
           stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        try:
            for _ in range(50):
                if edge.poll() is not None:
                    output = edge.stdout.read() if edge.stdout else ""
                    raise RuntimeError(f"edge server exited\n{output}")
                try:
                    status, body = edge_request("open_upload", "bad-token")
                    if status == 401:
                        break
                except Exception:
                    pass
                time.sleep(0.2)
            else:
                raise RuntimeError("edge server did not become ready")
            for _ in range(50):
                if sync_edge.poll() is not None:
                    output = sync_edge.stdout.read() if sync_edge.stdout else ""
                    raise RuntimeError(f"sync edge server exited\n{output}")
                try:
                    status, body = edge_request("feed", "bad-token", SYNC_EDGE_PORT)
                    if status == 401:
                        break
                except Exception:
                    pass
                time.sleep(0.2)
            else:
                raise RuntimeError("sync edge server did not become ready")
            for _ in range(50):
                if sweep_edge.poll() is not None:
                    output = sweep_edge.stdout.read() if sweep_edge.stdout else ""
                    raise RuntimeError(f"sweep edge server exited\n{output}")
                try:
                    status, body = sweep_request(secret="wrong-secret")
                    if status == 401:
                        break
                except Exception:
                    pass
                time.sleep(0.2)
            else:
                raise RuntimeError("sweep edge server did not become ready")

            status, body = edge_request("open_upload", "bad-token")
            assert (status, body.get("error")) == (401, "not_signed_in")
            status, unregistered = edge_request(
                "open_upload", member, opId="00000000-0000-0000-0000-000000000399",
                itemId="00000000-0000-0000-0000-000000000299",
                expectedChunks=1, totalSealedBytes=43,
            )
            assert (status, unregistered.get("error")) == (403, "device_not_registered"), (status, unregistered)
            for device in (DEVICE_FIRST, DEVICE_SECOND):
                status, registered = edge_request(
                    "register_device", member, SYNC_EDGE_PORT,
                    deviceId=device, labelCiphertext=DEVICE_LABEL,
                )
                assert status == 200 and registered["registered"], (status, registered)
                status, retried_registration = edge_request(
                    "register_device", member, SYNC_EDGE_PORT,
                    deviceId=device, labelCiphertext=DEVICE_LABEL,
                )
                assert status == 200 and retried_registration == registered, (status, retried_registration)
            recovery_ciphertext = base64.b64encode(b"\x51" * 100).decode()
            recovery_body = dict(
                opId="00000000-0000-0000-0000-000000000305", ciphertext=recovery_ciphertext,
            )
            status, recovery = edge_request(
                "put_recovery_key", member, SYNC_EDGE_PORT, **recovery_body,
            )
            assert status == 200 and recovery["stored"] and recovery["outcome"] == "inserted", (status, recovery)
            status, recovery_retry = edge_request(
                "put_recovery_key", member, SYNC_EDGE_PORT, **recovery_body,
            )
            assert status == 200 and recovery_retry == recovery, (status, recovery_retry)
            status, recovery_conflict = edge_request(
                "put_recovery_key", member, SYNC_EDGE_PORT,
                opId="00000000-0000-0000-0000-000000000305",
                ciphertext=base64.b64encode(b"\x52" * 100).decode(),
            )
            assert (status, recovery_conflict.get("error")) == (409, "operation_conflict"), (status, recovery_conflict)
            print("LIBRARY LIVE RECOVERY ENVELOPE PASSED")

            op = "00000000-0000-0000-0000-000000000401"
            item = fixture["item_id"]
            chunk_ids = [chunk["id"] for chunk in fixture["chunks"]]
            ciphertexts = {
                chunk: (packed_path / "chunks" / chunk).read_bytes()
                for chunk in chunk_ids
            }
            total_sealed = sum(len(ciphertext) for ciphertext in ciphertexts.values())
            status, opened = edge_request(
                "open_upload", member, opId=op, itemId=item,
                expectedChunks=len(chunk_ids), totalSealedBytes=total_sealed,
            )
            assert status == 200 and opened["ok"], (status, opened)
            manifest = opened["manifestId"]
            status, retry = edge_request(
                "open_upload", member, opId=op, itemId=item,
                expectedChunks=len(chunk_ids), totalSealedBytes=total_sealed,
            )
            assert status == 200 and retry["manifestId"] == manifest, (status, retry)
            status, conflict = edge_request(
                "open_upload", member, opId=op, itemId=item, expectedChunks=1, totalSealedBytes=100,
            )
            assert (status, conflict.get("error")) == (409, "operation_conflict"), (status, conflict)
            status, added = edge_request(
                "add_chunks", member, manifestId=manifest,
                chunks=[
                    {"chunkId": chunk, "sealedBytes": len(ciphertexts[chunk])}
                    for chunk in chunk_ids
                ],
            )
            assert status == 200 and added["inserted"] == len(chunk_ids), (status, added)

            user = "00000000-0000-0000-0000-000000000001"
            for index, (chunk, ciphertext) in enumerate(ciphertexts.items()):
                status, signed = edge_request("sign_upload", member, manifestId=manifest, chunkId=chunk)
                assert status == 200 and signed["ok"] and not signed["alreadyPresent"], (status, signed)
                tampered = signed["url"][:-1] + ("0" if signed["url"][-1] != "0" else "1")
                tampered_status, _, _ = object_request("PUT", tampered, ciphertext)
                assert tampered_status == 403, tampered_status
                if index == 0:
                    cut_key = f"/library-live/owner/{user}/chunks/{chunk}"
                    ObjectStore.cut_once.add(cut_key)
                    cut = False
                    try:
                        object_request(
                            "PUT", signed["url"], ciphertext,
                            headers={"x-test-cut-once": "1"},
                        )
                    except (urllib.error.URLError, ConnectionError, http.client.HTTPException):
                        cut = True
                    assert cut, "simulated object-upload cut did not fail the first PUT"
                    assert cut_key not in ObjectStore.objects, "cut PUT left a partial object"
                put_status, _, _ = object_request("PUT", signed["url"], ciphertext)
                assert put_status == 200, put_status
                object_key = f"/library-live/owner/{user}/chunks/{chunk}"
                assert ObjectStore.objects[object_key] == ciphertext, "stored object bytes differ"
                status, completed = edge_request("complete_chunk", member, manifestId=manifest, chunkId=chunk)
                assert status == 200 and completed["sealedBytes"] == len(ciphertext), (status, completed)
                status, completed_retry = edge_request("complete_chunk", member, manifestId=manifest, chunkId=chunk)
                assert status == 200 and completed_retry == completed, (status, completed_retry)
            status, committed = edge_request("commit_upload", member, manifestId=manifest)
            assert status == 200 and committed["committed"], (status, committed)
            chunk_a = chunk_ids[0]
            status, download = edge_request("sign_download", member, chunkId=chunk_a)
            assert status == 200 and download["sealedBytes"] == len(ciphertexts[chunk_a]), (status, download)
            get_status, got, _ = object_request("GET", download["url"])
            assert get_status == 200 and got == ciphertexts[chunk_a], (get_status, len(got))

            # The same allowance boundary is enforced before an object-capability
            # is issued, not merely when a completed chunk reaches the ledger.
            # Disposable SQL setup moves only the usage gauge; the endpoint and
            # database enforce the real reservation path. The gauge is restored
            # from the ledger before unrelated lifecycle evidence continues.
            quota_chunk = "6" * 64
            quota_op = "00000000-0000-0000-0000-000000000412"
            quota_item = "00000000-0000-0000-0000-000000000213"
            psql_execute(pg_port, f"""
              update public.shelf_usage set stored_bytes = 4999999957
              where user_id = '{user}';
            """)
            status, quota_opened = edge_request(
                "open_upload", member, opId=quota_op, itemId=quota_item,
                expectedChunks=1, totalSealedBytes=43,
            )
            assert status == 200 and quota_opened["ok"], (status, quota_opened)
            quota_manifest = quota_opened["manifestId"]
            status, quota_added = edge_request(
                "add_chunks", member, manifestId=quota_manifest,
                chunks=[{"chunkId": quota_chunk, "sealedBytes": 43}],
            )
            assert status == 200 and quota_added["inserted"] == 1, (status, quota_added)
            psql_execute(pg_port, f"""
              update public.shelf_usage set stored_bytes = 5000000000
              where user_id = '{user}';
            """)
            status, quota_signed = edge_request(
                "sign_upload", member, manifestId=quota_manifest, chunkId=quota_chunk,
            )
            assert (status, quota_signed.get("error")) == (409, "quota_exceeded"), (status, quota_signed)
            quota_key = f"/library-live/owner/{user}/chunks/{quota_chunk}"
            assert quota_key not in ObjectStore.objects, "quota-refused upload landed an object"

            psql_execute(pg_port, f"""
              update public.shelf_manifests
              set state = 'aborted', aborted_at = now()
              where user_id = '{user}' and manifest_id = '{quota_manifest}';
            """)
            over_chunk = "e" * 64
            status, over_opened = edge_request(
                "open_upload", member,
                opId="00000000-0000-0000-0000-000000000413",
                itemId="00000000-0000-0000-0000-000000000214",
                expectedChunks=1, totalSealedBytes=43,
            )
            assert status == 200 and over_opened["ok"], (status, over_opened)
            status, over_added = edge_request(
                "add_chunks", member, manifestId=over_opened["manifestId"],
                chunks=[{"chunkId": over_chunk, "sealedBytes": 43}],
            )
            assert (status, over_added.get("error")) == (409, "quota_exceeded"), (status, over_added)
            over_rows = int(psql_scalar(pg_port, f"""
              select count(*) from public.shelf_manifest_chunks
              where user_id = '{user}' and manifest_id = '{over_opened["manifestId"]}'
            """))
            assert over_rows == 0, "quota-refused declaration was partially committed"
            psql_execute(pg_port, f"""
              delete from public.shelf_manifests
              where user_id = '{user}' and manifest_id in ('{quota_manifest}', '{over_opened["manifestId"]}');
              update public.shelf_usage usage
              set stored_bytes = coalesce((
                select sum(ledger.sealed_bytes) from public.shelf_chunks ledger
                where ledger.user_id = usage.user_id
              ), 0)
              where usage.user_id = '{user}';
            """)
            print("LIBRARY LIVE UPLOAD QUOTA PASSED")

            # Hosted recompaction uses a rewrite-specific object generation. The
            # backend-check chunk is live-referenced here, rewritten from 100 to
            # 43 bytes through the member endpoint, and then downloaded through
            # its new ledger key. The bytes are opaque ciphertext to the server;
            # this backend boundary validates object/version/accounting safety,
            # while the core's own recompaction tests validate ciphertext format.
            psql_execute(pg_port, f"""
              insert into public.shelf_items(user_id, item_id, record_version, ciphertext, operation_id)
              values ('{user}', '00000000-0000-0000-0000-000000000202', 2,
                decode(repeat('14', 40), 'hex'), '00000000-0000-0000-0000-000000000308');
              insert into public.shelf_item_chunks(user_id, item_id, chunk_id)
              values ('{user}', '00000000-0000-0000-0000-000000000202', '{backend_chunk_a}');
            """)
            rewrite_op = "00000000-0000-0000-0000-000000000411"
            status, rewrite_signed = edge_request(
                "sign_rewrite", member, opId=rewrite_op, chunkId=backend_chunk_a, sealedBytes=43,
            )
            assert status == 200 and rewrite_signed["ok"], (status, rewrite_signed)
            rewrite_key = rewrite_signed["objectKey"]
            assert rewrite_key.endswith(f"/rewrite/{rewrite_op}"), rewrite_signed
            rewrite_bytes = b"r" * 43
            put_status, _, _ = object_request("PUT", rewrite_signed["url"], rewrite_bytes)
            assert put_status == 200, put_status
            status, rewrite_done = edge_request(
                "complete_rewrite", member, opId=rewrite_op, chunkId=backend_chunk_a,
            )
            assert status == 200 and rewrite_done["sealedBytes"] == 43, (status, rewrite_done)
            status, rewrite_retry = edge_request(
                "complete_rewrite", member, opId=rewrite_op, chunkId=backend_chunk_a,
            )
            assert status == 200 and rewrite_retry == rewrite_done, (status, rewrite_retry)
            status, rewritten_download = edge_request("sign_download", member, chunkId=backend_chunk_a)
            assert status == 200 and rewritten_download["sealedBytes"] == 43, (status, rewritten_download)
            get_status, rewritten_got, _ = object_request("GET", rewritten_download["url"])
            assert get_status == 200 and rewritten_got == rewrite_bytes, (get_status, len(rewritten_got))
            print("LIBRARY LIVE RECOMPACTION PASSED")

            # The committed object session can now be admitted as a server-ordered
            # ciphertext sync row. The rewrite fixture's live item is itself a
            # sealed sync row, so derive the next server admission order rather
            # than depending on a hard-coded sequence number.
            base_revision = int(psql_scalar(pg_port, """
              select coalesce(max(server_revision), 0) from (
                select server_revision from public.shelf_items
                union all
                select server_revision from public.shelf_collections
              ) revisions
            """))
            write_revision = base_revision + 1
            tombstone_revision = write_revision + 1
            sync_ciphertext = base64.b64encode((packed_path / "record.bin").read_bytes()).decode()
            sync_op = "00000000-0000-0000-0000-000000000701"
            write_body = dict(
                opId=sync_op, targetKind="item", targetId=item, writeKind="upsert",
                baseRevision=None, ciphertext=sync_ciphertext, manifestId=manifest,
            )
            status, written = edge_request("write", member, SYNC_EDGE_PORT, **write_body)
            assert status == 200 and written["outcome"] == "applied" and written["serverRevision"] == write_revision, (status, written)
            status, retried = edge_request("write", member, SYNC_EDGE_PORT, **write_body)
            assert status == 200 and retried == written, (status, retried)
            changed = dict(write_body)
            changed["ciphertext"] = base64.b64encode(b"changed-sealed-record" + b"\0" * 21).decode()
            status, changed_retry = edge_request("write", member, SYNC_EDGE_PORT, **changed)
            assert (status, changed_retry.get("error")) == (409, "operation_conflict"), (status, changed_retry)

            stale_body = dict(changed)
            stale_body.update(opId="00000000-0000-0000-0000-000000000702", baseRevision=1)
            status, stale = edge_request("write", member, SYNC_EDGE_PORT, **stale_body)
            assert status == 200 and stale["outcome"] == "conflict" and stale["serverRevision"] is None, (status, stale)
            status, stale_retry = edge_request("write", member, SYNC_EDGE_PORT, **stale_body)
            assert status == 200 and stale_retry == stale, (status, stale_retry)

            tomb_body = dict(write_body)
            tomb_body.update(
                opId="00000000-0000-0000-0000-000000000703", writeKind="delete",
                baseRevision=write_revision, manifestId=None,
            )
            status, tombed = edge_request("write", member, SYNC_EDGE_PORT, **tomb_body)
            assert status == 200 and tombed["outcome"] == "applied" and tombed["serverRevision"] == tombstone_revision, (status, tombed)
            status, feed = edge_request(
                "feed", member, SYNC_EDGE_PORT, cursor=0, limit=50, deviceId=DEVICE_SECOND,
            )
            assert status == 200 and feed["cursor"] == tombstone_revision and feed["complete"], (status, feed)
            assert [row["serverRevision"] for row in feed["rows"]] == [1, 2, base_revision, tombstone_revision], feed
            latest = feed["rows"][-1]
            assert latest["targetKind"] == "item" and latest["targetId"] == item and latest["tombstoned"], latest
            assert latest["ciphertext"] == sync_ciphertext, latest
            status, second_page = edge_request(
                "feed", member, SYNC_EDGE_PORT, cursor=tombstone_revision, limit=50, deviceId=DEVICE_SECOND,
            )
            assert status == 200 and second_page["rows"] == [] and second_page["cursor"] == tombstone_revision and second_page["complete"], (status, second_page)

            # The member-visible usage row carries the exact sealed metadata
            # bytes measured by the database. This is reporting evidence only;
            # it does not charge those bytes against the chunk allowance.
            expected_metadata = int(psql_scalar(pg_port, f"""
              select coalesce((select sum(octet_length(ciphertext)) from public.shelf_items where user_id = '{user}'), 0)
                   + coalesce((select sum(octet_length(ciphertext)) from public.shelf_collections where user_id = '{user}'), 0)
            """))
            usage_rows = rest_get("shelf_usage?select=stored_bytes,metadata_bytes,updated_at", member)
            assert len(usage_rows) == 1, usage_rows
            assert usage_rows[0]["metadata_bytes"] == expected_metadata, (usage_rows, expected_metadata)
            assert expected_metadata > 0, "live sync evidence did not store metadata ciphertext"
            print("LIBRARY LIVE METADATA USAGE PASSED")

            # A second registered key-holding device identity downloads the
            # sealed record and chunks through member/device-scoped endpoints;
            # core shelf@2 code opens the record, manifest, chunks and original.
            download_dir = crypto_temp / "downloaded-second-device"
            (download_dir / "chunks").mkdir(parents=True)
            (download_dir / "record.bin").write_bytes(base64.b64decode(latest["ciphertext"]))
            for chunk in chunk_ids:
                status, signed_download = edge_request(
                    "sign_download", member, chunkId=chunk, deviceId=DEVICE_SECOND,
                )
                assert status == 200 and signed_download["sealedBytes"] == len(ciphertexts[chunk]), (status, signed_download)
                get_status, sealed, _ = object_request("GET", signed_download["url"])
                assert get_status == 200, (chunk, get_status)
                (download_dir / "chunks" / chunk).write_bytes(sealed)
            cargo = shutil.which("cargo") or "/home/ubuntu/.cargo/bin/cargo"
            verify = subprocess.run([
                cargo, "run", "-q", "-p", "dutiva-core", "--features", "library",
                "--example", "library-hosted-e2e-crypto", "--", "verify",
                str(source_path), str(packed_path / "fixture.json"), str(download_dir),
            ], cwd=ROOT, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            assert verify.returncode == 0 and "CRYPTO VERIFY PASSED" in verify.stdout, verify.stdout

            # Replacement admission on a second disposable member captures only
            # the removed opaque chunk object, drains it through the real edge
            # and object server, and never treats the live replacement chunk as
            # deletion evidence. A following tombstone then cleans the current
            # generation through the same exact path.
            replacement_user = "00000000-0000-0000-0000-000000000002"
            replacement_member = jwt("authenticated", replacement_user)
            SupabaseShapeProxy.member_tokens[replacement_member] = replacement_user
            replacement_item = "00000000-0000-0000-0000-000000000220"
            replaced_chunk = "4" * 64
            current_chunk = "5" * 64
            replacement_manifest = "00000000-0000-0000-0000-000000000520"
            owner2_root = f"/library-live/owner/{replacement_user}/chunks/"
            ObjectStore.objects[owner2_root + replaced_chunk] = b"o" * 100
            ObjectStore.objects[owner2_root + current_chunk] = b"n" * 120
            psql_execute(pg_port, f"""
              insert into auth.users values ('{replacement_user}', 'replacement@example.test');
              insert into public.shelf_accounts(user_id) values ('{replacement_user}');
              insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes) values
                ('{replacement_user}', '{replaced_chunk}',
                 'owner/{replacement_user}/chunks/{replaced_chunk}', 100),
                ('{replacement_user}', '{current_chunk}',
                 'owner/{replacement_user}/chunks/{current_chunk}', 120);
              insert into public.shelf_items(user_id, item_id, record_version, ciphertext, operation_id)
              values ('{replacement_user}', '{replacement_item}', 2,
                decode(repeat('22', 40), 'hex'), '00000000-0000-0000-0000-000000000320');
              insert into public.shelf_item_chunks(user_id, item_id, chunk_id)
              values ('{replacement_user}', '{replacement_item}', '{replaced_chunk}');
              insert into public.shelf_manifests(
                user_id, manifest_id, item_id, shelf_format, operation_id,
                expected_chunks, total_sealed_bytes, state, expires_at, committed_at
              ) values (
                '{replacement_user}', '{replacement_manifest}', '{replacement_item}', 2,
                '00000000-0000-0000-0000-000000000321', 1, 120, 'committed',
                now() + interval '10 minutes', now()
              );
              insert into public.shelf_manifest_chunks(user_id, manifest_id, chunk_id, sealed_bytes)
              values ('{replacement_user}', '{replacement_manifest}', '{current_chunk}', 120);
            """)
            status, registered_replacement = edge_request(
                "register_device", replacement_member, SYNC_EDGE_PORT,
                deviceId=DEVICE_FIRST, labelCiphertext=DEVICE_LABEL,
            )
            assert status == 200 and registered_replacement["registered"], (status, registered_replacement)
            replacement_base = int(psql_scalar(pg_port, f"""
              select server_revision from public.shelf_items
              where user_id = '{replacement_user}' and item_id = '{replacement_item}'
            """))
            replacement_ciphertext = base64.b64encode(b"a" * 40).decode()
            replacement_write = dict(
                opId="00000000-0000-0000-0000-000000000720", targetKind="item",
                targetId=replacement_item, writeKind="upsert", baseRevision=replacement_base,
                ciphertext=replacement_ciphertext, manifestId=replacement_manifest,
            )
            status, replacement_written = edge_request("write", replacement_member, SYNC_EDGE_PORT, **replacement_write)
            assert status == 200 and replacement_written["outcome"] == "applied", (status, replacement_written)
            pending = int(psql_scalar(pg_port, f"""
              select public.shelf_item_object_cleanup_pending('{replacement_user}', '{replacement_item}')
            """))
            assert pending == 1, pending
            status, cleanup_status = edge_request(
                "cleanup_status", replacement_member, itemIds=[replacement_item],
            )
            assert status == 200 and cleanup_status["items"] == [
                {"itemId": replacement_item, "itemRemaining": 1},
            ], (status, cleanup_status)
            status, replacement_cleanup = edge_request(
                "delete_item_chunks", replacement_member, itemId=replacement_item,
            )
            assert status == 200 and replacement_cleanup["itemRemaining"] == 0, (status, replacement_cleanup)
            assert owner2_root + replaced_chunk not in ObjectStore.objects, "replaced object remains"
            assert ObjectStore.objects[owner2_root + current_chunk] == b"n" * 120, "live replacement object was deleted"
            current_refs = int(psql_scalar(pg_port, f"""
              select count(*) from public.shelf_item_chunks
              where user_id = '{replacement_user}' and item_id = '{replacement_item}'
                and chunk_id = '{current_chunk}'
            """))
            assert current_refs == 1, current_refs

            replacement_tombstone = dict(replacement_write)
            replacement_tombstone.update(
                opId="00000000-0000-0000-0000-000000000721", writeKind="delete",
                baseRevision=replacement_written["serverRevision"], manifestId=None,
            )
            status, replacement_tombed = edge_request(
                "write", replacement_member, SYNC_EDGE_PORT, **replacement_tombstone,
            )
            assert status == 200 and replacement_tombed["outcome"] == "applied", (status, replacement_tombed)
            status, replacement_tomb_cleanup = edge_request(
                "delete_item_chunks", replacement_member, itemId=replacement_item,
            )
            assert status == 200 and replacement_tomb_cleanup["itemRemaining"] == 0, (status, replacement_tomb_cleanup)
            assert owner2_root + current_chunk not in ObjectStore.objects, "current replacement tombstone object remains"
            print("LIBRARY LIVE REPLACEMENT CLEANUP PASSED")

            # Lifecycle sweep: a 30-day tombstone and an expired upload are
            # prepared in SQL, including one object that was never ledgered.
            # The internal sweep endpoint—not a member credential—must delete
            # both ciphertext objects through the durable outbox.
            lifecycle_item = "00000000-0000-0000-0000-000000000205"
            lifecycle_chunk = "9" * 64
            orphan_chunk = "8" * 64
            lifecycle_manifest = "00000000-0000-0000-0000-000000000306"
            ObjectStore.objects[owner_root + lifecycle_chunk] = b"r" * 100
            ObjectStore.objects[owner_root + orphan_chunk] = b"o" * 100
            psql_execute(pg_port, f"""
              insert into public.shelf_items(user_id, item_id, record_version, ciphertext, operation_id, tombstoned_at)
              values ('00000000-0000-0000-0000-000000000001', '{lifecycle_item}', 2,
                decode(repeat('13', 40), 'hex'), '00000000-0000-0000-0000-000000000306', now() - interval '31 days');
              insert into public.shelf_chunks(user_id, chunk_id, object_key, sealed_bytes)
              values ('00000000-0000-0000-0000-000000000001', '{lifecycle_chunk}',
                'owner/00000000-0000-0000-0000-000000000001/chunks/{lifecycle_chunk}', 100);
              insert into public.shelf_item_chunks(user_id, item_id, chunk_id)
              values ('00000000-0000-0000-0000-000000000001', '{lifecycle_item}', '{lifecycle_chunk}');
              insert into public.shelf_manifests(user_id, manifest_id, item_id, shelf_format, operation_id,
                expected_chunks, total_sealed_bytes, created_at, expires_at)
              values ('00000000-0000-0000-0000-000000000001', '{lifecycle_manifest}',
                '00000000-0000-0000-0000-000000000206', 2, '00000000-0000-0000-0000-000000000307',
                1, 100, now() - interval '2 days', now() - interval '17 minutes');
              insert into public.shelf_manifest_chunks(user_id, manifest_id, chunk_id, sealed_bytes)
              values ('00000000-0000-0000-0000-000000000001', '{lifecycle_manifest}', '{orphan_chunk}', 100);
            """)
            status, swept = sweep_request(itemLimit=10, manifestLimit=10, userLimit=4, deleteBatch=1)
            assert status == 200 and swept["swept"], (status, swept)
            assert swept["expiredUploads"] == 1 and swept["retentionItems"] == 1, swept
            assert swept["queuedChunks"] == 2 and swept["deletedObjects"] == 3, swept
            assert swept["finishedErasures"] == 0 and swept["preparationComplete"], swept
            assert owner_root + lifecycle_chunk not in ObjectStore.objects, "retention object remains"
            assert owner_root + orphan_chunk not in ObjectStore.objects, "expired-upload orphan object remains"
            status, sweep_denied = sweep_request(secret="wrong-secret")
            assert (status, sweep_denied.get("error")) == (401, "not_authorized"), (status, sweep_denied)
            print("LIBRARY LIVE LIFECYCLE SWEEP PASSED")

            # Export is paginated ciphertext/object evidence: sync rows carry
            # sealed records, while the object pages carry only opaque chunk ids,
            # sizes and short-lived signed GET URLs.
            lifecycle_revision = int(psql_scalar(pg_port, """
              select max(server_revision) from public.shelf_items
              where user_id = '00000000-0000-0000-0000-000000000001'
            """))
            status, exported = edge_request(
                "export", member, SYNC_EDGE_PORT, cursor=0, limit=50, deviceId=DEVICE_SECOND,
            )
            assert status == 200 and exported["complete"], (status, exported)
            assert [row["serverRevision"] for row in exported["rows"]] == [
                1, 2, base_revision, tombstone_revision, lifecycle_revision,
            ], exported
            assert exported["allowanceBytes"] == 5000000000, exported
            assert exported["storedBytes"] == total_sealed + 343, exported
            expected_export_metadata = int(psql_scalar(pg_port, f"""
              select coalesce((select sum(octet_length(ciphertext)) from public.shelf_items where user_id = '{user}'), 0)
                   + coalesce((select sum(octet_length(ciphertext)) from public.shelf_collections where user_id = '{user}'), 0)
            """))
            assert exported["metadataBytes"] == expected_export_metadata, exported
            assert len(exported["devices"]) == 2, exported
            assert exported["recoveryKey"]["format"] == 1, exported
            assert exported["recoveryKey"]["ciphertext"] == recovery_ciphertext, exported
            exported_chunks = {}
            after_chunk = None
            while True:
                page_fields = {"limit": 2}
                if after_chunk is not None:
                    page_fields["afterChunkId"] = after_chunk
                status, page = edge_request("export_chunks", member, **page_fields)
                assert status == 200, (status, page)
                for entry in page["chunks"]:
                    chunk = entry["chunkId"]
                    assert chunk not in exported_chunks, "export repeated a chunk"
                    get_status, sealed, _ = object_request("GET", entry["url"])
                    assert get_status == 200 and len(sealed) == entry["sealedBytes"], (chunk, get_status)
                    exported_chunks[chunk] = sealed
                if page["complete"]:
                    break
                after_chunk = page["cursor"]
            assert set(exported_chunks) == set(chunk_ids) | {delete_chunk, backend_chunk_a, backend_chunk_b}, exported_chunks.keys()
            for chunk in chunk_ids:
                assert exported_chunks[chunk] == ciphertexts[chunk], "export object bytes differ"

            status, deleted = edge_request(
                "delete_item_chunks", member, itemId="00000000-0000-0000-0000-000000000204",
            )
            assert status == 200 and deleted["deleted"] == 1 and deleted["remaining"] == 0, (status, deleted)
            assert delete_key not in ObjectStore.objects, "object delete did not reach the object store"

            # Erasure begins while one signed PUT is still usable. The aborted lifecycle
            # upload also remains as conservative deletion evidence. The object
            # is deliberately not completed into the ledger: this is the lost
            # completion/orphaned-object case. Erasure must remain pending
            # until the signed-PUT drain window has passed, then delete that
            # deterministic object key too.
            erasure_orphan_chunk = "7" * 64
            status, orphan_open = edge_request(
                "open_upload", member, opId="00000000-0000-0000-0000-000000000410",
                itemId="00000000-0000-0000-0000-000000000210",
                expectedChunks=1, totalSealedBytes=43,
            )
            assert status == 200, (status, orphan_open)
            orphan_manifest = orphan_open["manifestId"]
            status, orphan_added = edge_request(
                "add_chunks", member, manifestId=orphan_manifest,
                chunks=[{"chunkId": erasure_orphan_chunk, "sealedBytes": 43}],
            )
            assert status == 200 and orphan_added["inserted"] == 1, (status, orphan_added)
            status, orphan_signed = edge_request(
                "sign_upload", member, manifestId=orphan_manifest, chunkId=erasure_orphan_chunk,
            )
            assert status == 200 and not orphan_signed["alreadyPresent"], (status, orphan_signed)

            erasure_op = "00000000-0000-0000-0000-000000000901"
            status, erased = edge_request("erase_account", member, operationId=erasure_op)
            expected_erasure_chunks = len(chunk_ids) + 4
            assert status == 202 and erased["erased"] and erased["stage"] == "objects_pending", (status, erased)
            assert erased["chunkCount"] == expected_erasure_chunks, erased
            assert erased["deletedObjects"] == 2, erased
            owner_prefix = f"/library-live/owner/{user}/chunks/"
            assert any(key.startswith(owner_prefix) for key in ObjectStore.objects), "signed chunks were deleted before their PUT drain window"

            # The already-signed URL remains valid even though the database
            # rows that authorized it are gone. This is the external effect the
            # drain window must outlast.
            put_status, _, _ = object_request("PUT", orphan_signed["url"], b"z" * 43)
            assert put_status == 200, put_status
            assert owner_root + erasure_orphan_chunk in ObjectStore.objects, "in-flight signed PUT did not land"

            remaining_object_rows = int(psql_scalar(pg_port, f"""
              select count(*) from public.shelf_object_deletions where user_id = '{user}'
            """))
            canonical_orphans = int(psql_scalar(pg_port, f"""
              select count(*) from public.shelf_object_deletions
              where user_id = '{user}' and chunk_id = '{backend_chunk_a}'
                and object_key = 'owner/{user}/chunks/{backend_chunk_a}'
                and not delete_ledger
            """))
            assert canonical_orphans == 1, "erasure must include the orphaned canonical duplicate beside the live rewrite object"

            psql_execute(pg_port, f"""
              update public.shelf_object_deletions
              set not_before = now() - interval '1 minute'
              where user_id = '{user}';
            """)
            status, erasure_retry = edge_request("erase_account", member, operationId=erasure_op)
            assert status == 200 and erasure_retry["erased"] and erasure_retry["stage"] == "finished", (status, erasure_retry)
            assert erasure_retry["chunkCount"] == expected_erasure_chunks, erasure_retry
            assert erasure_retry["deletedObjects"] == remaining_object_rows, erasure_retry
            assert not any(key.startswith(owner_prefix) for key in ObjectStore.objects), "erasure left a chunk object"
            auth_users = psql_scalar(pg_port, f"""
              select count(*) from auth.users where id = '{user}'
            """)
            assert auth_users == "0", auth_users
            status, forbidden = edge_request("erase_account", replacement_member, operationId=erasure_op)
            assert (status, forbidden.get("error")) == (403, "forbidden"), (status, forbidden)
            # Once the Auth identity is gone the deleted session cannot
            # authenticate. The random operation id alone is the exact-retry
            # credential, and only for the receipt it names.
            SupabaseShapeProxy.member_tokens.pop(member, None)
            status, erasure_retry = edge_request("erase_account", "", operationId=erasure_op)
            assert status == 200 and erasure_retry["erased"] and erasure_retry["stage"] == "finished", (status, erasure_retry)
            assert erasure_retry["chunkCount"] == expected_erasure_chunks and erasure_retry["deletedObjects"] == 0, erasure_retry
            status, no_receipt = edge_request(
                "erase_account", "", operationId="00000000-0000-0000-0000-000000000902",
            )
            assert (status, no_receipt.get("error")) == (401, "not_signed_in"), (status, no_receipt)
            erased_user = "00000000-0000-0000-0000-000000000001"
            remaining_rows = psql_scalar(pg_port, f"""
              select (select count(*) from public.shelf_accounts where user_id = '{erased_user}')
                + (select count(*) from public.shelf_devices where user_id = '{erased_user}')
                + (select count(*) from public.shelf_keys where user_id = '{erased_user}')
                + (select count(*) from public.shelf_items where user_id = '{erased_user}')
                + (select count(*) from public.shelf_collections where user_id = '{erased_user}')
                + (select count(*) from public.shelf_sync_operations where user_id = '{erased_user}')
                + (select count(*) from public.shelf_chunks where user_id = '{erased_user}')
                + (select count(*) from public.shelf_item_chunks where user_id = '{erased_user}')
                + (select count(*) from public.shelf_manifests where user_id = '{erased_user}')
                + (select count(*) from public.shelf_manifest_chunks where user_id = '{erased_user}')
                + (select count(*) from public.shelf_usage where user_id = '{erased_user}')
                + (select count(*) from public.shelf_rate_windows where user_id = '{erased_user}')
                + (select count(*) from public.shelf_object_deletions where user_id = '{erased_user}')
                + (select count(*) from public.shelf_item_object_cleanup where user_id = '{erased_user}')
                + (select count(*) from public.shelf_chunk_rewrites where user_id = '{erased_user}')
            """)
            assert remaining_rows == "0", remaining_rows
            receipts = psql_scalar(pg_port, f"""
              select count(*) from public.shelf_erasure_operations
              where user_id = '{erased_user}' and stage = 'finished'
            """)
            assert receipts == "1", receipts
        finally:
            for process in (edge, sync_edge, sweep_edge):
                process.terminate()
                try:
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    process.kill()
            objects.shutdown()
            objects.server_close()
        proxy.shutdown()
        proxy.server_close()
        print("LIBRARY LIVE POSTGREST PASSED")
        print("LIBRARY LIVE EDGE OBJECT PASSED")
        print("LIBRARY LIVE SYNC PASSED")
        print("LIBRARY LIVE END TO END PASSED")
        print("LIBRARY LIVE EXPORT ERASURE PASSED")
        print("LIBRARY LIVE LIFECYCLE PASSED")
    finally:
        subprocess.run(["docker", "rm", "-f", REST], stderr=subprocess.DEVNULL, stdout=subprocess.DEVNULL)
        subprocess.run(["docker", "rm", "-f", PG], stderr=subprocess.DEVNULL, stdout=subprocess.DEVNULL)
        shutil.rmtree(crypto_temp, ignore_errors=True)


if __name__ == "__main__":
    main()
