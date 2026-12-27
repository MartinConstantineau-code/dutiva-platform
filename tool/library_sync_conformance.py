#!/usr/bin/env python3
"""Endpoint-neutral Library synchronization conformance runner.

The initial runner implements the checked-in subset in
`docs/specs/library-sync-conformance-cases.json`. `portable-local` owns a
disposable PostgreSQL/object/endpoint fixture and its test-only control hook.
`other` runs member-visible cases against caller-supplied endpoint URLs and
skips cases whose control capability is unavailable.
"""
import argparse
import base64
from contextlib import contextmanager
from dataclasses import dataclass
import hashlib
import hmac
import json
import ipaddress
import os
from pathlib import Path
import secrets
import shutil
import socket
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request
import urllib.parse
import uuid
from http.server import ThreadingHTTPServer

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "backends/library/supabase/tests"))
import library_live_postgrest as live_fixture  # noqa: E402
from library_live_postgrest import ObjectStore, object_request  # noqa: E402

DENO = os.environ.get("DENO") or shutil.which("deno") or "/home/ubuntu/toolchain/deno/deno"
CASES_PATH = ROOT / "docs/specs/library-sync-conformance-cases.json"
DEVICE_LABEL = base64.b64encode(b"\x41" * 40).decode()
ALT_DEVICE_LABEL = base64.b64encode(b"\x42" * 40).decode()


class CaseFailure(AssertionError):
    pass


def need(condition, message, evidence=None):
    if not condition:
        detail = message if evidence is None else f"{message}: {evidence!r}"
        raise CaseFailure(detail)


def free_port():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


def psql(pg_uri, sql):
    subprocess.run(
        ["psql", pg_uri, "-v", "ON_ERROR_STOP=1", "-q", "-c", sql],
        check=True,
        stdout=subprocess.DEVNULL,
    )


def psql_scalar(pg_uri, sql):
    result = subprocess.run(
        ["psql", pg_uri, "-v", "ON_ERROR_STOP=1", "-qAt", "-c", sql],
        check=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
    )
    return result.stdout.strip()


class NoRedirectHandler(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


JSON_OPENER = urllib.request.build_opener(NoRedirectHandler)


def endpoint_url_allowed(value, name):
    parsed = urllib.parse.urlparse(value)
    if parsed.username or parsed.password or parsed.query or parsed.fragment:
        raise ValueError(f"{name} must not contain credentials, query text or a fragment")
    if parsed.scheme == "https" and parsed.hostname:
        return parsed.geturl()
    if parsed.scheme == "http" and parsed.hostname:
        host = parsed.hostname.lower()
        loopback = host == "localhost"
        try:
            loopback = loopback or ipaddress.ip_address(host).is_loopback
        except ValueError:
            pass
        if loopback:
            return parsed.geturl()
    raise ValueError(f"{name} must be HTTPS, or loopback HTTP for a local fixture")


def post_json(url, body, headers=None, timeout=15):
    req = urllib.request.Request(
        url,
        data=json.dumps(body).encode(),
        method="POST",
        headers={"content-type": "application/json", **(headers or {})},
    )
    try:
        with JSON_OPENER.open(req, timeout=timeout) as res:
            return res.status, json.loads(res.read())
    except urllib.error.HTTPError as err:
        try:
            return err.code, json.loads(err.read())
        except Exception:
            return err.code, {"ok": False, "error": "non_json_response"}


@dataclass
class Endpoints:
    sync_url: str
    storage_url: str
    sweep_url: str | None
    token: str
    expired_token: str | None = None
    revoked_token: str | None = None
    sweep_secret: str | None = None


@dataclass
class Context:
    endpoints: Endpoints
    control: object | None
    user_id: str
    device_id: str
    item_id: str
    chunk_id: str
    manifest_id: str | None = None
    sealed: bytes = b""
    record_ciphertext: str = ""
    server_revision: int | None = None
    initial_stored_bytes: int | None = None

    def request(self, surface, action, token, device_id=None, **fields):
        body = dict(fields)
        body["action"] = action
        if action != "register_device":
            body.setdefault("deviceId", device_id or self.device_id)
        url = {
            "sync": self.endpoints.sync_url,
            "storage": self.endpoints.storage_url,
            "sweep": self.endpoints.sweep_url,
        }[surface]
        need(url, f"missing {surface} endpoint URL")
        return post_json(url, body, {"authorization": f"Bearer {token}"})

    def sweep(self, secret, body=None):
        need(self.endpoints.sweep_url, "missing sweep endpoint URL")
        return post_json(
            self.endpoints.sweep_url,
            {} if body is None else body,
            {"x-library-sweep": secret},
        )


def expect_refusal(result, status, error, label):
    code, body = result
    need((code, body.get("error")) == (status, error), label, result)
    return {"status": code, "error": error}


def case_inactive_tokens(ctx):
    evidence = []
    for name, token in (
        ("wrong", "wrong-token"),
        ("expired", ctx.endpoints.expired_token),
        ("revoked", ctx.endpoints.revoked_token),
    ):
        need(token, f"missing {name} token capability")
        evidence.append(expect_refusal(
            ctx.request("sync", "feed", token, cursor=0),
            401,
            "not_signed_in",
            f"{name} token was accepted",
        ))
    return {"refusals": evidence}


def case_device_registration(ctx):
    unregistered = str(uuid.uuid4())
    unregistered_refusal = expect_refusal(
        ctx.request(
            "storage", "open_upload", ctx.endpoints.token,
            device_id=unregistered,
            opId=str(uuid.uuid4()),
            itemId=ctx.item_id,
            expectedChunks=1,
            totalSealedBytes=64,
        ),
        403,
        "device_not_registered",
        "unregistered device was accepted",
    )
    first_status, first = ctx.request(
        "sync", "register_device", ctx.endpoints.token,
        deviceId=ctx.device_id,
        labelCiphertext=DEVICE_LABEL,
    )
    need(first_status == 200 and first.get("registered") is True, "device registration failed", (first_status, first))
    retry_status, retry = ctx.request(
        "sync", "register_device", ctx.endpoints.token,
        deviceId=ctx.device_id,
        labelCiphertext=DEVICE_LABEL,
    )
    need(retry_status == 200 and retry == first, "device registration exact retry differed", (first, retry))
    conflict = expect_refusal(
        ctx.request(
            "sync", "register_device", ctx.endpoints.token,
            deviceId=ctx.device_id,
            labelCiphertext=ALT_DEVICE_LABEL,
        ),
        409,
        "device_conflict",
        "altered same-device registration was accepted",
    )
    status, exported = ctx.request("sync", "export", ctx.endpoints.token, cursor=0)
    need(status == 200 and isinstance(exported.get("storedBytes"), int), "initial export accounting failed", (status, exported))
    ctx.initial_stored_bytes = exported["storedBytes"]
    return {
        "unregisteredRefusal": unregistered_refusal,
        "exactRetry": retry_status == 200,
        "alteredConflict": conflict,
    }


def case_invalid_base64(ctx):
    refusal = expect_refusal(
        ctx.request(
            "sync", "write", ctx.endpoints.token,
            opId=str(uuid.uuid4()),
            targetKind="item",
            targetId=ctx.item_id,
            writeKind="upsert",
            baseRevision=None,
            ciphertext="!!!!",
            manifestId=str(uuid.uuid4()),
        ),
        400,
        "invalid_request",
        "noncanonical base64 reached admission",
    )
    return {"refusal": refusal}


def case_open_upload(ctx):
    ctx.sealed = bytes((index * 7) % 256 for index in range(64))
    open_body = dict(
        opId=str(uuid.uuid4()),
        itemId=ctx.item_id,
        expectedChunks=1,
        totalSealedBytes=len(ctx.sealed),
    )
    status, opened = ctx.request("storage", "open_upload", ctx.endpoints.token, **open_body)
    need(status == 200 and opened.get("ok") is True and opened.get("manifestId"), "open_upload failed", (status, opened))
    ctx.manifest_id = opened["manifestId"]
    status, retry = ctx.request("storage", "open_upload", ctx.endpoints.token, **open_body)
    need(status == 200 and retry.get("manifestId") == ctx.manifest_id, "open_upload exact retry differed", (opened, retry))
    altered = dict(open_body, totalSealedBytes=len(ctx.sealed) + 1)
    conflict = expect_refusal(
        ctx.request("storage", "open_upload", ctx.endpoints.token, **altered),
        409,
        "operation_conflict",
        "altered open_upload reuse was accepted",
    )
    return {"manifestIdPresent": True, "exactRetry": True, "alteredConflict": conflict}


def case_object_roundtrip(ctx):
    need(ctx.manifest_id and ctx.sealed, "upload case did not establish state")
    status, added = ctx.request(
        "storage", "add_chunks", ctx.endpoints.token,
        manifestId=ctx.manifest_id,
        chunks=[{"chunkId": ctx.chunk_id, "sealedBytes": len(ctx.sealed)}],
    )
    need(status == 200 and added.get("inserted") == 1, "add_chunks failed", (status, added))
    status, signed = ctx.request(
        "storage", "sign_upload", ctx.endpoints.token,
        manifestId=ctx.manifest_id,
        chunkId=ctx.chunk_id,
    )
    need(status == 200 and signed.get("alreadyPresent") is False and signed.get("url"), "sign_upload failed", (status, {k: v for k, v in signed.items() if k != "url"}))
    put_status, _, _ = object_request("PUT", signed["url"], ctx.sealed)
    need(200 <= put_status < 300, "signed object PUT failed", put_status)
    status, completed = ctx.request(
        "storage", "complete_chunk", ctx.endpoints.token,
        manifestId=ctx.manifest_id,
        chunkId=ctx.chunk_id,
    )
    need(status == 200 and completed.get("sealedBytes") == len(ctx.sealed), "complete_chunk failed", (status, completed))
    status, completed_retry = ctx.request(
        "storage", "complete_chunk", ctx.endpoints.token,
        manifestId=ctx.manifest_id,
        chunkId=ctx.chunk_id,
    )
    need(status == 200 and completed_retry == completed, "complete_chunk exact retry differed", (completed, completed_retry))
    status, committed = ctx.request(
        "storage", "commit_upload", ctx.endpoints.token,
        manifestId=ctx.manifest_id,
    )
    need(status == 200 and committed.get("committed") is True, "commit_upload failed", (status, committed))
    status, download = ctx.request(
        "storage", "sign_download", ctx.endpoints.token,
        chunkId=ctx.chunk_id,
    )
    need(status == 200 and download.get("sealedBytes") == len(ctx.sealed) and download.get("url"), "sign_download failed", (status, {k: v for k, v in download.items() if k != "url"}))
    get_status, got, _ = object_request("GET", download["url"])
    need(get_status == 200 and got == ctx.sealed, "signed object GET bytes differed", {"status": get_status, "bytes": len(got)})
    return {"sealedBytes": len(ctx.sealed), "objectRoundTrip": True, "completionExactRetry": True}


def case_sync_write_feed(ctx):
    need(ctx.manifest_id, "missing committed manifest")
    ctx.record_ciphertext = base64.b64encode(b"R" * 40).decode()
    write_body = dict(
        opId=str(uuid.uuid4()),
        targetKind="item",
        targetId=ctx.item_id,
        writeKind="upsert",
        baseRevision=None,
        ciphertext=ctx.record_ciphertext,
        manifestId=ctx.manifest_id,
    )
    status, written = ctx.request("sync", "write", ctx.endpoints.token, **write_body)
    revision = written.get("serverRevision")
    need(
        status == 200 and written.get("outcome") == "applied" and isinstance(revision, int) and revision > 0,
        "sync write failed",
        (status, written),
    )
    ctx.server_revision = revision
    status, retry = ctx.request("sync", "write", ctx.endpoints.token, **write_body)
    need(status == 200 and retry == written, "sync write exact retry differed", (written, retry))
    altered = dict(write_body, ciphertext=base64.b64encode(b"S" * 40).decode())
    conflict = expect_refusal(
        ctx.request("sync", "write", ctx.endpoints.token, **altered),
        409,
        "operation_conflict",
        "altered sync write reuse was accepted",
    )
    status, feed = ctx.request("sync", "feed", ctx.endpoints.token, cursor=0, limit=50)
    rows = feed.get("rows") if isinstance(feed, dict) else None
    need(status == 200 and isinstance(rows, list), "feed failed", (status, feed))
    matching = [row for row in rows if row.get("targetId") == ctx.item_id]
    need(len(matching) == 1 and matching[0].get("ciphertext") == ctx.record_ciphertext, "feed did not return exact ciphertext", matching)
    need(matching[0].get("serverRevision") == ctx.server_revision, "feed revision differed", matching[0])
    status, continuation = ctx.request("sync", "feed", ctx.endpoints.token, cursor=ctx.server_revision, limit=50)
    need(
        status == 200 and continuation.get("complete") is True and continuation.get("rows") == [],
        "feed cursor continuation was not empty and complete",
        (status, continuation),
    )
    return {"serverRevisionPositive": True, "exactRetry": True, "feedRow": True, "alteredConflict": conflict}


def case_export(ctx):
    status, exported = ctx.request("sync", "export", ctx.endpoints.token, cursor=0)
    need(status == 200 and exported.get("ok") is True, "export failed", (status, exported))
    need(ctx.initial_stored_bytes is not None, "registration case did not capture initial export accounting")
    expected_bytes = ctx.initial_stored_bytes + len(ctx.sealed)
    need(exported.get("storedBytes") == expected_bytes, "export stored byte accounting differed", exported)
    devices = exported.get("devices")
    need(isinstance(devices, list) and any(row.get("deviceId") == ctx.device_id for row in devices), "export omitted device", devices)
    rows = exported.get("rows")
    need(isinstance(rows, list) and any(row.get("targetId") == ctx.item_id for row in rows), "export omitted item row", rows)
    return {"storedBytes": expected_bytes, "devicePresent": True, "itemPresent": True}


def case_cleanup_status(ctx):
    status, cleanup = ctx.request(
        "storage", "cleanup_status", ctx.endpoints.token,
        itemIds=[ctx.item_id],
    )
    expected = [{"itemId": ctx.item_id, "itemRemaining": 0}]
    need(status == 200 and cleanup.get("items") == expected, "cleanup_status array evidence differed", (status, cleanup))
    return {"items": expected}


def case_sweep(ctx):
    need(ctx.endpoints.sweep_secret, "missing sweep secret capability")
    wrong = expect_refusal(ctx.sweep("wrong-secret", {}), 401, "not_authorized", "wrong sweep secret was accepted")
    status, swept = ctx.sweep(ctx.endpoints.sweep_secret, {})
    need(status == 200 and swept.get("ok") is True, "authorized empty sweep failed", (status, swept))
    need(swept.get("expiredUploads") == 0, "empty fixture reported expired uploads", swept)
    return {"wrongSecretRefusal": wrong, "emptyPass": True}


def case_erasure(ctx):
    need(ctx.control, "missing control hook")
    operation_id = str(uuid.uuid4())
    status, erasing = ctx.request(
        "storage", "erase_account", ctx.endpoints.token,
        operationId=operation_id,
    )
    need(status == 202 and erasing.get("stage") == "objects_pending", "erasure did not respect signed-url drainage", (status, erasing))
    need(erasing.get("chunkCount") == 1 and erasing.get("sealedBytes") == len(ctx.sealed), "erasure ciphertext accounting differed", erasing)
    need(ctx.control.owner_object_exists(ctx.user_id), "signed object was deleted before its drain window")
    ctx.control.accelerate_deletions(ctx.user_id)
    status, erased = ctx.request(
        "storage", "erase_account", ctx.endpoints.token,
        operationId=operation_id,
    )
    need(status == 200 and erased.get("stage") == "finished", "erasure did not finish after lifecycle acceleration", (status, erased))
    need(erased.get("deletedObjects") >= 1, "erasure deleted no object", erased)
    need(not ctx.control.owner_object_exists(ctx.user_id), "erasure left a member object")
    need(ctx.control.auth_identity_count(ctx.user_id) == 0, "auth identity survived erasure")
    token_count = ctx.control.member_token_count(ctx.user_id)
    if token_count is not None:
        need(token_count == 0, "member tokens survived erasure")
    status, retry = ctx.request(
        "storage", "erase_account", "",
        operationId=operation_id,
    )
    need(status == 200 and retry.get("stage") == "finished" and retry.get("deletedObjects") == 0, "unauthenticated exact erasure retry differed", (status, retry))
    missing = expect_refusal(
        ctx.request(
            "storage", "erase_account", "",
            operationId=str(uuid.uuid4()),
        ),
        401,
        "not_signed_in",
        "unknown erasure receipt was accepted",
    )
    token_refusal = expect_refusal(
        ctx.request("sync", "feed", ctx.endpoints.token, cursor=0),
        401,
        "not_signed_in",
        "erased member token still authenticated",
    )
    return {
        "drainageObserved": True,
        "objectDeleted": True,
        "authAndTokensRemoved": True,
        "memberTokenEvidence": token_count == 0 if token_count is not None else "not_applicable",
        "exactRetry": True,
        "unknownReceiptRefusal": missing,
        "erasedTokenRefusal": token_refusal,
    }


CASE_IMPL = {
    "auth.inactive-token-refusals": case_inactive_tokens,
    "device.registration-exact-retry": case_device_registration,
    "transport.invalid-write-base64-refused": case_invalid_base64,
    "upload.open-exact-retry-conflict": case_open_upload,
    "upload.chunk-object-roundtrip": case_object_roundtrip,
    "sync.write-exact-retry-feed": case_sync_write_feed,
    "sync.export-metadata": case_export,
    "storage.cleanup-status-array": case_cleanup_status,
    "sweep.authorization-and-empty-pass": case_sweep,
    "erasure.drainage-and-exact-retry": case_erasure,
}


class PortableControl:
    def __init__(self, admin_uri):
        self.admin_uri = admin_uri

    def accelerate_deletions(self, user_id):
        psql(self.admin_uri, (
            "update public.shelf_object_deletions set not_before = now() - interval '1 minute' "
            f"where user_id = '{user_id}';"
        ))

    def owner_object_exists(self, user_id):
        prefix = f"/library-live/owner/{user_id}/chunks/"
        return any(key.startswith(prefix) for key in ObjectStore.objects)

    def auth_identity_count(self, user_id):
        return int(psql_scalar(self.admin_uri, f"select count(*) from auth.users where id = '{user_id}'"))

    def member_token_count(self, user_id):
        return int(psql_scalar(
            self.admin_uri,
            f"select count(*) from public.library_portable_tokens where user_id = '{user_id}'",
        ))


@contextmanager
def portable_local_fixture():
    suffix = f"{os.getpid()}-{int(time.time())}"
    pg = f"library-conformance-pg-{suffix}"
    server = None
    objects = None
    try:
        subprocess.run(["docker", "rm", "-f", pg], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        subprocess.run([
            "docker", "run", "--rm", "-d", "--name", pg,
            "-e", "POSTGRES_PASSWORD=test", "-p", "127.0.0.1::5432", "postgres:18",
        ], check=True, stdout=subprocess.DEVNULL)
        port_line = subprocess.check_output(["docker", "port", pg, "5432/tcp"], text=True).strip().splitlines()[0]
        pg_port = int(port_line.rsplit(":", 1)[1])
        env = os.environ.copy()
        env["PGPASSWORD"] = "test"
        subprocess.run(
            ["bash", str(ROOT / "tool/wait_postgres.sh"), "127.0.0.1", str(pg_port), "postgres", "postgres"],
            check=True,
            env=env,
        )
        admin_uri = f"postgres://postgres:test@127.0.0.1:{pg_port}/postgres"
        subprocess.run(
            [str(ROOT / "backends/library/portable/migrate.sh"), admin_uri],
            check=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
        )

        user_id = str(uuid.uuid4())
        service_password = secrets.token_urlsafe(18)
        token = secrets.token_urlsafe(32)
        expired_token = secrets.token_urlsafe(32)
        revoked_token = secrets.token_urlsafe(32)
        token_hash = hashlib.sha256(token.encode()).hexdigest()
        expired_hash = hashlib.sha256(expired_token.encode()).hexdigest()
        revoked_hash = hashlib.sha256(revoked_token.encode()).hexdigest()
        psql(admin_uri, f"alter role service_role login password '{service_password}';")
        psql(admin_uri, "alter database postgres set DateStyle = 'SQL, DMY';")
        psql(admin_uri, f"select public.library_portable_provision_member('{user_id}', '{token_hash}', null);")
        psql(admin_uri, f"select public.library_portable_provision_member('{user_id}', '{expired_hash}', now() - interval '1 second');")
        psql(admin_uri, f"select public.library_portable_provision_member('{user_id}', '{revoked_hash}', null);")
        psql(admin_uri, f"update public.library_portable_tokens set revoked_at = now() where token_hash = '{revoked_hash}';")

        object_port = free_port()
        ObjectStore.objects.clear()
        objects = ThreadingHTTPServer(("127.0.0.1", object_port), PutNoContentObjectStore)
        threading.Thread(target=objects.serve_forever, daemon=True).start()

        portable_port = free_port()
        server_env = os.environ.copy()
        server_env.update({
            "LIBRARY_PG_URL": f"postgres://service_role:{service_password}@127.0.0.1:{pg_port}/postgres",
            "LIBRARY_PORTABLE_PORT": str(portable_port),
            "LIBRARY_S3_ENDPOINT": f"http://127.0.0.1:{object_port}",
            "LIBRARY_S3_BUCKET": "library-live",
            "LIBRARY_S3_REGION": "ca-east-006",
            "LIBRARY_S3_ACCESS_KEY_ID": "localkey",
            "LIBRARY_S3_SECRET_ACCESS_KEY": "localsecret",
            "LIBRARY_SWEEP_SECRET": "portable-conformance-sweep-secret",
        })
        server = subprocess.Popen(
            [
                DENO, "run", "--allow-env", "--allow-net",
                str(ROOT / "backends/library/portable/functions/server.ts"),
            ],
            cwd=ROOT / "backends/library/portable",
            env=server_env,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
        )
        for _ in range(80):
            if server.poll() is not None:
                output = server.stdout.read() if server.stdout else ""
                raise RuntimeError(f"portable server exited\n{output}")
            try:
                with urllib.request.urlopen(f"http://127.0.0.1:{portable_port}/health", timeout=1) as res:
                    if res.status == 200:
                        break
            except Exception:
                pass
            time.sleep(0.2)
        else:
            raise RuntimeError("portable server did not become ready")

        endpoints = Endpoints(
            sync_url=f"http://127.0.0.1:{portable_port}/sync",
            storage_url=f"http://127.0.0.1:{portable_port}/storage",
            sweep_url=f"http://127.0.0.1:{portable_port}/sweep",
            token=token,
            expired_token=expired_token,
            revoked_token=revoked_token,
            sweep_secret="portable-conformance-sweep-secret",
        )
        yield endpoints, PortableControl(admin_uri), user_id
    finally:
        if server is not None:
            server.terminate()
            try:
                server.wait(timeout=5)
            except subprocess.TimeoutExpired:
                server.kill()
        if objects is not None:
            objects.shutdown()
            objects.server_close()
        subprocess.run(["docker", "rm", "-f", pg], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)



def reference_member_jwt(sub, token_id, expires_at):
    def part(value):
        raw = json.dumps(value, separators=(",", ":")).encode()
        return base64.urlsafe_b64encode(raw).rstrip(b"=")

    header = part({"alg": "HS256", "typ": "JWT"})
    payload = part({
        "role": "authenticated",
        "iat": 1766000000,
        "exp": expires_at,
        "sub": sub,
        "jti": token_id,
    })
    signature = hmac.new(
        live_fixture.JWT_SECRET.encode(),
        header + b"." + payload,
        hashlib.sha256,
    ).digest()
    return (header + b"." + payload + b"." + base64.urlsafe_b64encode(signature).rstrip(b"=")).decode()


class PutNoContentObjectStore(ObjectStore):
    """Object double variant proving endpoints/clients accept a 204 PUT."""

    def send_response(self, code, message=None):
        if self.command == "PUT" and code == 200:
            code = 204
        super().send_response(code, message)


class ReferenceConformanceProxy(live_fixture.SupabaseShapeProxy):
    """Supabase-shaped proxy with explicit inactive-token simulation."""

    member_tokens = {}
    inactive_tokens = set()
    pg_port = None

    def reject_user(self):
        payload = json.dumps({"message": "invalid JWT"}).encode()
        self.send_response(401)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def auth_user(self):
        token = (self.headers.get("authorization") or "").removeprefix("Bearer ")
        if token in type(self).inactive_tokens:
            self.reject_user()
            return
        user_id = type(self).member_tokens.get(token)
        if user_id and type(self).pg_port:
            env = os.environ.copy()
            env["PGPASSWORD"] = "test"
            count = subprocess.check_output([
                "psql", "-X", "-A", "-t", "-h", "127.0.0.1", "-p", str(type(self).pg_port),
                "-U", "postgres", "-d", "postgres",
                "-c", f"select count(*) from auth.users where id = '{user_id}'",
            ], env=env, text=True).strip()
            if count == "0":
                self.reject_user()
                return
        super().auth_user()


class ReferenceControl:
    def __init__(self, pg_port):
        self.pg_port = pg_port

    def execute(self, sql):
        env = os.environ.copy()
        env["PGPASSWORD"] = "test"
        subprocess.run([
            "psql", "-X", "-v", "ON_ERROR_STOP=1", "-h", "127.0.0.1", "-p", str(self.pg_port),
            "-U", "postgres", "-d", "postgres", "-q", "-c", sql,
        ], env=env, check=True, stdout=subprocess.DEVNULL)

    def scalar(self, sql):
        env = os.environ.copy()
        env["PGPASSWORD"] = "test"
        return subprocess.check_output([
            "psql", "-X", "-A", "-t", "-v", "ON_ERROR_STOP=1", "-h", "127.0.0.1",
            "-p", str(self.pg_port), "-U", "postgres", "-d", "postgres", "-c", sql,
        ], env=env, text=True).strip()

    def accelerate_deletions(self, user_id):
        self.execute(
            "update public.shelf_object_deletions set not_before = now() - interval '1 minute' "
            f"where user_id = '{user_id}';"
        )

    def owner_object_exists(self, user_id):
        prefix = f"/library-live/owner/{user_id}/chunks/"
        return any(key.startswith(prefix) for key in ObjectStore.objects)

    def auth_identity_count(self, user_id):
        return int(self.scalar(f"select count(*) from auth.users where id = '{user_id}'"))

    def member_token_count(self, user_id):
        # The reference binding delegates token state to the Supabase-shaped auth
        # surface; it has no portable bearer-token table to inspect.
        return None


@contextmanager
def reference_local_fixture():
    suffix = f"{os.getpid()}-{int(time.time())}"
    pg = f"library-conformance-ref-pg-{suffix}"
    rest = f"library-conformance-ref-rest-{suffix}"
    user_id = "00000000-0000-0000-0000-000000000001"
    proxy = None
    objects = None
    edges = []
    try:
        subprocess.run(["docker", "rm", "-f", pg], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        subprocess.run(["docker", "rm", "-f", rest], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        subprocess.run([
            "docker", "run", "--rm", "-d", "--name", pg,
            "-e", "POSTGRES_PASSWORD=test", "-p", "127.0.0.1::5432", "postgres:18",
        ], check=True, stdout=subprocess.DEVNULL)
        port_line = subprocess.check_output(["docker", "port", pg, "5432/tcp"], text=True).strip().splitlines()[0]
        pg_port = int(port_line.rsplit(":", 1)[1])
        env = os.environ.copy()
        env["PGPASSWORD"] = "test"
        subprocess.run(
            ["bash", str(ROOT / "tool/wait_postgres.sh"), "127.0.0.1", str(pg_port), "postgres", "postgres"],
            check=True,
            env=env,
        )
        fixture_load = subprocess.run([
            "psql", "-X", "-v", "ON_ERROR_STOP=1", "-h", "127.0.0.1", "-p", str(pg_port),
            "-U", "postgres", "-d", "postgres",
            "-f", str(ROOT / "backends/library/supabase/tests/library_live_fixture.sql"),
        ], cwd=ROOT / "backends/library/supabase/tests", env=env, stdout=subprocess.PIPE,
           stderr=subprocess.STDOUT, text=True)
        if fixture_load.returncode != 0:
            raise RuntimeError(f"reference fixture migration failed\n{fixture_load.stdout}")

        control = ReferenceControl(pg_port)
        # The checked-in live fixture includes two tombstoned rows solely for its
        # own lifecycle assertions. Remove those seeded rows so this neutral run
        # starts from a member account with no ciphertext objects.
        control.execute(f"""
            delete from public.shelf_item_chunks where user_id = '{user_id}';
            delete from public.shelf_items where user_id = '{user_id}';
            delete from public.shelf_collections where user_id = '{user_id}';
            delete from public.shelf_object_deletions where user_id = '{user_id}';
            delete from public.shelf_chunks where user_id = '{user_id}';
        """)

        rest_port = free_port()
        rest_password = secrets.token_urlsafe(18)
        control.execute(f"alter role authenticator login password '{rest_password}' noinherit;")
        rest_uri = f"postgres://authenticator:{rest_password}@127.0.0.1:{pg_port}/postgres"
        subprocess.run([
            "docker", "run", "--rm", "-d", "--name", rest, "--network", "host",
            "-e", f"PGRST_DB_URI={rest_uri}",
            "-e", "PGRST_DB_SCHEMAS=public",
            "-e", "PGRST_DB_ANON_ROLE=anon",
            "-e", f"PGRST_JWT_SECRET={live_fixture.JWT_SECRET}",
            "-e", f"PGRST_SERVER_PORT={rest_port}",
            "-e", "PGRST_SERVER_HOST=127.0.0.1",
            "postgrest/postgrest:v14.1",
        ], check=True, stdout=subprocess.DEVNULL)
        for _ in range(60):
            try:
                urllib.request.urlopen(f"http://127.0.0.1:{rest_port}/", timeout=1).close()
                break
            except urllib.error.HTTPError:
                break
            except Exception:
                time.sleep(0.25)
        else:
            logs = subprocess.run(["docker", "logs", rest], text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT).stdout
            raise RuntimeError(f"PostgREST did not become ready\n{logs}")

        live_fixture.REST_PORT = rest_port
        proxy_port = free_port()
        ReferenceConformanceProxy.member_tokens = {}
        ReferenceConformanceProxy.inactive_tokens = set()
        ReferenceConformanceProxy.pg_port = pg_port
        proxy = ThreadingHTTPServer(("127.0.0.1", proxy_port), ReferenceConformanceProxy)
        threading.Thread(target=proxy.serve_forever, daemon=True).start()

        object_port = free_port()
        ObjectStore.objects.clear()
        objects = ThreadingHTTPServer(("127.0.0.1", object_port), PutNoContentObjectStore)
        threading.Thread(target=objects.serve_forever, daemon=True).start()

        member = reference_member_jwt(user_id, "active", 1899000000)
        expired_token = reference_member_jwt(user_id, "expired", 1766000001)
        revoked_token = reference_member_jwt(user_id, "revoked", 1899000000)
        ReferenceConformanceProxy.member_tokens.update({
            member: user_id,
            expired_token: user_id,
            revoked_token: user_id,
        })
        ReferenceConformanceProxy.inactive_tokens.update({expired_token, revoked_token})

        storage_port = free_port()
        sync_port = free_port()
        sweep_port = free_port()
        sweep_secret = "reference-conformance-sweep-secret"
        edge_env = os.environ.copy()
        edge_env.update({
            "SUPABASE_URL": f"http://127.0.0.1:{proxy_port}",
            "SUPABASE_SERVICE_ROLE_KEY": live_fixture.jwt("service_role"),
            "SUPABASE_ANON_KEY": live_fixture.jwt("anon"),
            "LIBRARY_S3_ENDPOINT": f"http://127.0.0.1:{object_port}",
            "LIBRARY_S3_BUCKET": "library-live",
            "LIBRARY_S3_REGION": "ca-east-006",
            "LIBRARY_S3_ACCESS_KEY_ID": "localkey",
            "LIBRARY_S3_SECRET_ACCESS_KEY": "localsecret",
            "LIBRARY_LIVE_EDGE_PORT": str(storage_port),
            "LIBRARY_SYNC_LIVE_EDGE_PORT": str(sync_port),
            "LIBRARY_SWEEP_LIVE_EDGE_PORT": str(sweep_port),
            "LIBRARY_SWEEP_SECRET": sweep_secret,
        })
        edge_specs = [
            ("storage", "library-storage/live_server.ts", storage_port),
            ("sync", "library-sync/live_server.ts", sync_port),
            ("sweep", "library-sweep/live_server.ts", sweep_port),
        ]
        for name, script, _port in edge_specs:
            process = subprocess.Popen([
                DENO, "run", "--allow-env", "--allow-net=127.0.0.1",
                str(ROOT / f"backends/library/supabase/functions/{script}"),
            ], cwd=ROOT / "backends/library/supabase/functions", env=edge_env,
               stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            edges.append((name, process))
        endpoints = Endpoints(
            sync_url=f"http://127.0.0.1:{sync_port}",
            storage_url=f"http://127.0.0.1:{storage_port}",
            sweep_url=f"http://127.0.0.1:{sweep_port}",
            token=member,
            expired_token=expired_token,
            revoked_token=revoked_token,
            sweep_secret=sweep_secret,
        )
        for name, process in edges:
            for _ in range(80):
                if process.poll() is not None:
                    output = process.stdout.read() if process.stdout else ""
                    raise RuntimeError(f"{name} edge server exited\n{output}")
                try:
                    if name == "storage":
                        status, body = post_json(endpoints.storage_url, {"action": "open_upload"}, {"authorization": "Bearer bad-token"})
                    elif name == "sync":
                        status, body = post_json(endpoints.sync_url, {"action": "feed"}, {"authorization": "Bearer bad-token"})
                    else:
                        status, body = post_json(endpoints.sweep_url, {}, {"x-library-sweep": "wrong-secret"})
                    if status == 401:
                        break
                except Exception:
                    pass
                time.sleep(0.2)
            else:
                raise RuntimeError(f"{name} edge server did not become ready")

        yield endpoints, control, user_id
    finally:
        for _name, process in edges:
            if process.poll() is None:
                process.terminate()
                try:
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    process.kill()
        if proxy is not None:
            proxy.shutdown()
            proxy.server_close()
        if objects is not None:
            objects.shutdown()
            objects.server_close()
        subprocess.run(["docker", "rm", "-f", rest], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        subprocess.run(["docker", "rm", "-f", pg], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def load_credential(reference, name):
    if not reference:
        return None
    if reference.startswith("env:"):
        value = os.environ.get(reference[4:])
        if not value:
            raise ValueError(f"{name} environment reference is unset: {reference}")
        return value.strip()
    if reference.startswith("file:"):
        return Path(reference[5:]).read_text().strip()
    path = Path(reference)
    if path.is_file():
        return path.read_text().strip()
    raise ValueError(f"{name} must be env:NAME, file:PATH or an existing file path; literal credentials are not accepted")


def available_capabilities(endpoints, control):
    capabilities = set()
    if endpoints.expired_token and endpoints.revoked_token:
        capabilities.add("inactive-tokens")
    if endpoints.sweep_url and endpoints.sweep_secret:
        capabilities.add("sweep-secret")
    if control:
        capabilities.update({"control:lifecycle", "control:object-evidence", "control:auth-evidence"})
    return capabilities


def run_cases(endpoints, control, user_id, profile, report_path, fixture_dir):
    fixture_dir.mkdir(parents=True, exist_ok=True)
    report_path.parent.mkdir(parents=True, exist_ok=True)
    manifest = json.loads(CASES_PATH.read_text())
    capabilities = available_capabilities(endpoints, control)
    ctx = Context(
        endpoints=endpoints,
        control=control,
        user_id=user_id,
        device_id=str(uuid.uuid4()),
        item_id=str(uuid.uuid4()),
        chunk_id=secrets.token_hex(32),
    )
    results = {}
    started = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
    for entry in manifest["cases"]:
        case_id = entry["id"]
        missing = [capability for capability in entry.get("capabilities", []) if capability not in capabilities]
        failed_dependencies = [
            dependency for dependency in entry.get("dependsOn", [])
            if results.get(dependency, {}).get("outcome") != "passed"
        ]
        if missing:
            results[case_id] = {
                "outcome": "skipped",
                "reason": "missing capabilities: " + ", ".join(missing),
            }
            continue
        if failed_dependencies:
            results[case_id] = {
                "outcome": "skipped",
                "reason": "dependency did not pass: " + ", ".join(failed_dependencies),
            }
            continue
        try:
            evidence = CASE_IMPL[case_id](ctx)
            results[case_id] = {"outcome": "passed", "evidence": evidence}
        except (urllib.error.URLError, TimeoutError, ConnectionError) as err:
            results[case_id] = {
                "outcome": "failed",
                "errorKind": "transport_uncertainty",
                "error": str(err),
            }
        except CaseFailure as err:
            results[case_id] = {
                "outcome": "failed",
                "errorKind": "state_or_refusal_mismatch",
                "error": str(err),
            }
        except Exception as err:
            results[case_id] = {
                "outcome": "failed",
                "errorKind": "harness_error",
                "error": str(err),
            }
    finished = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
    counts = {"passed": 0, "failed": 0, "skipped": 0}
    for result in results.values():
        counts[result["outcome"]] += 1
    report = {
        "version": 1,
        "profile": profile,
        "manifest": str(CASES_PATH.relative_to(ROOT)),
        "manifestStatus": manifest.get("status"),
        "startedAt": started,
        "finishedAt": finished,
        "capabilities": sorted(capabilities),
        "counts": counts,
        "conformanceComplete": False,
        "cases": results,
    }
    report_path.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")
    return counts


def parse_args():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sync-base-url")
    parser.add_argument("--storage-base-url")
    parser.add_argument("--sweep-base-url")
    parser.add_argument("--member-token")
    parser.add_argument("--expired-token")
    parser.add_argument("--revoked-token")
    parser.add_argument("--sweep-secret")
    parser.add_argument("--fixture-dir", required=True)
    parser.add_argument("--profile", choices=["reference-local", "portable-local", "other"], required=True)
    parser.add_argument("--report", required=True)
    parser.add_argument(
        "--destructive-member-fixture",
        action="store_true",
        help="required with --profile other because the runner erases the supplied member fixture",
    )
    return parser.parse_args()


def main():
    args = parse_args()
    fixture_dir = Path(args.fixture_dir)
    report_path = Path(args.report)
    if args.profile == "reference-local":
        with reference_local_fixture() as (endpoints, control, user_id):
            counts = run_cases(endpoints, control, user_id, args.profile, report_path, fixture_dir)
    elif args.profile == "portable-local":
        with portable_local_fixture() as (endpoints, control, user_id):
            counts = run_cases(endpoints, control, user_id, args.profile, report_path, fixture_dir)
    else:
        missing = [name for name in ("sync_base_url", "storage_base_url", "member_token") if getattr(args, name) is None]
        if missing:
            raise SystemExit("other profile requires --sync-base-url, --storage-base-url and --member-token")
        if not args.destructive_member_fixture:
            raise SystemExit("other profile mutates and erases the supplied member; pass --destructive-member-fixture only for a disposable fixture")
        sync_url = endpoint_url_allowed(args.sync_base_url, "sync endpoint")
        storage_url = endpoint_url_allowed(args.storage_base_url, "storage endpoint")
        sweep_url = endpoint_url_allowed(args.sweep_base_url, "sweep endpoint") if args.sweep_base_url else None
        endpoints = Endpoints(
            sync_url=sync_url,
            storage_url=storage_url,
            sweep_url=sweep_url,
            token=load_credential(args.member_token, "member token"),
            expired_token=load_credential(args.expired_token, "expired token"),
            revoked_token=load_credential(args.revoked_token, "revoked token"),
            sweep_secret=load_credential(args.sweep_secret, "sweep secret"),
        )
        counts = run_cases(endpoints, None, "external-member", args.profile, report_path, fixture_dir)
    print(
        "library sync conformance subset: "
        f"{counts['passed']} passed, {counts['failed']} failed, {counts['skipped']} skipped; "
        f"report {report_path}"
    )
    return 1 if counts["failed"] else 0


if __name__ == "__main__":
    raise SystemExit(main())
