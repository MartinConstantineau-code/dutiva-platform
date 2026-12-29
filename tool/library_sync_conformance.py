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
import concurrent.futures
from contextlib import contextmanager
from dataclasses import dataclass
import hashlib
import hmac
import http.client
import json
import ipaddress
import os
from pathlib import Path
import re
import secrets
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request
import urllib.parse
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "backends/library/supabase/tests"))
import library_live_postgrest as live_fixture  # noqa: E402
from library_live_postgrest import ObjectStore, object_request  # noqa: E402

sys.path.insert(0, str(ROOT / "tool"))
import library_sync_reference_fixture as host_fixture  # noqa: E402

# Host-only fixtures may use PostgreSQL binaries outside PATH. Child shell
# scripts (portable migrations, pairing provisioning, the reference shape
# proxy and ReferenceControl) intentionally invoke `psql` by name, so make
# the explicit operator override visible to the whole runner process rather
# than only to initdb/pg_ctl readiness probes.
if os.environ.get("DUTIVA_PG_BIN"):
    _pg_bin_dir = str(Path(os.environ["DUTIVA_PG_BIN"]).resolve())
    if _pg_bin_dir not in os.environ.get("PATH", "").split(os.pathsep):
        os.environ["PATH"] = _pg_bin_dir + os.pathsep + os.environ.get("PATH", "")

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


def docker_available():
    if not shutil.which("docker"):
        return False
    probe = subprocess.run(
        ["docker", "info"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )
    return probe.returncode == 0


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


def valid_uuid_text(value):
    if not isinstance(value, str):
        return False
    try:
        return str(uuid.UUID(value)) == value
    except ValueError:
        return False


def pairing_secret():
    raw = secrets.token_bytes(20)
    encoded = base64.b32encode(raw).decode().rstrip("=")
    return raw, "DLP1-" + "-".join(encoded[index:index + 4] for index in range(0, 32, 4))


def device_credential_secret():
    raw = secrets.token_bytes(32)
    return raw, base64.urlsafe_b64encode(raw).rstrip(b"=").decode()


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


def post_json_dropped_after_forward(target_url, body, headers):
    """Forward one JSON POST to target_url, then close without a client response."""
    forwarded = threading.Event()
    upstream = {}

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, fmt, *args):
            return

        def do_POST(self):
            length = int(self.headers.get("content-length") or "0")
            payload = self.rfile.read(length)
            forward_headers = {
                key: value for key, value in self.headers.items()
                if key.lower() not in {"host", "content-length", "connection"}
            }
            req = urllib.request.Request(
                target_url,
                data=payload,
                method="POST",
                headers=forward_headers,
            )
            try:
                with JSON_OPENER.open(req, timeout=15) as res:
                    upstream["status"] = res.status
                    upstream["body"] = res.read()
            except urllib.error.HTTPError as err:
                upstream["status"] = err.code
                upstream["body"] = err.read()
            finally:
                forwarded.set()
            self.close_connection = True

    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    server.daemon_threads = True
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    proxy_url = f"http://127.0.0.1:{server.server_address[1]}/"
    try:
        try:
            result = post_json(proxy_url, body, headers=headers)
            raise CaseFailure(f"lossy proxy unexpectedly returned a response: {result}")
        except (urllib.error.URLError, TimeoutError, ConnectionError, http.client.HTTPException):
            pass
        need(forwarded.wait(5), "lossy proxy did not forward the mutation")
        need(200 <= upstream.get("status", 0) < 300, "lossy proxy upstream mutation failed", upstream.get("status"))
        return upstream["status"], json.loads(upstream["body"])
    finally:
        server.shutdown()
        server.server_close()
        thread.join(timeout=5)


@dataclass
class Endpoints:
    sync_url: str
    storage_url: str
    sweep_url: str | None
    token: str
    expired_token: str | None = None
    revoked_token: str | None = None
    sweep_secret: str | None = None
    pairing_url: str | None = None
    device_id: str | None = None
    unregistered_token: str | None = None
    unregistered_device_id: str | None = None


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
    initial_write_body: dict | None = None
    response_loss_collection_id: str | None = None
    erasure_extra_chunks: int = 0
    erasure_extra_bytes: int = 0
    dedupe_chunk_id: str | None = None
    dedupe_bytes: bytes = b""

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

    def pairing_request(self, action, token=None, **fields):
        need(self.endpoints.pairing_url, "missing pairing endpoint URL")
        body = dict(fields)
        body["action"] = action
        headers = {"authorization": f"Bearer {token}"} if token else None
        return post_json(self.endpoints.pairing_url, body, headers)

    def pair_device(self, device_id):
        """Return a credential for device_id, using DLP1 when the profile exposes it."""
        if not self.endpoints.pairing_url:
            return self.endpoints.token
        pairing_raw, pairing_text = pairing_secret()
        create_body = {
            "action": "create_pairing",
            "deviceId": self.device_id,
            "opId": str(uuid.uuid4()),
            "pairingHash": hashlib.sha256(pairing_raw).hexdigest(),
        }
        status, created = post_json(
            self.endpoints.pairing_url,
            create_body,
            {"authorization": f"Bearer {self.endpoints.token}"},
        )
        need(status == 200 and created.get("expiresAt"), "pairing creation failed", (status, created))
        credential_raw, credential_text = device_credential_secret()
        claim_body = {
            "action": "claim_pairing",
            "pairingSecret": pairing_text,
            "deviceId": device_id,
            "credentialHash": hashlib.sha256(credential_raw).hexdigest(),
            "claimId": str(uuid.uuid4()),
        }
        status, claimed = post_json(self.endpoints.pairing_url, claim_body)
        need(status == 200 and claimed.get("claimed") is True and valid_uuid_text(claimed.get("memberId")), "pairing claim failed", (status, claimed))
        return credential_text

    def sweep(self, secret, body=None):
        need(self.endpoints.sweep_url, "missing sweep endpoint URL")
        return post_json(
            self.endpoints.sweep_url,
            {} if body is None else body,
            {"x-library-sweep": secret},
        )


def need_wellformed_feed_page(status, feed, cursor, limit, label):
    """Assert the wire-level feed page contract (protocol section 7.3): rows
    carry strictly ascending integer serverRevisions beyond the incoming
    cursor, the page cursor is the last returned revision (or the incoming
    cursor when empty), completion is a truthful boolean, and the row count
    stays inside the requested limit. Empty pages cannot be incomplete: a
    single oversized record is always returned alone, so an empty incomplete
    page would make paging progress impossible."""
    need(status == 200 and isinstance(feed, dict), f"{label}: feed page did not succeed", (status, feed))
    rows = feed.get("rows")
    need(isinstance(rows, list), f"{label}: feed rows missing", feed)
    need(isinstance(feed.get("complete"), bool), f"{label}: completion flag missing or not boolean", feed)
    page_cursor = feed.get("cursor")
    need(isinstance(page_cursor, int) and not isinstance(page_cursor, bool), f"{label}: page cursor missing", feed)
    revisions = []
    for row in rows:
        revision = row.get("serverRevision") if isinstance(row, dict) else None
        need(
            isinstance(revision, int) and not isinstance(revision, bool) and revision > cursor,
            f"{label}: row revision missing or not strictly beyond the incoming cursor",
            row,
        )
        revisions.append(revision)
    for earlier, later in zip(revisions, revisions[1:]):
        need(
            earlier < later,
            f"{label}: rows not strictly ascending by serverRevision",
            revisions,
        )
    if rows:
        need(
            page_cursor == revisions[-1],
            f"{label}: page cursor is not the last returned server revision",
            (page_cursor, revisions),
        )
    else:
        need(
            page_cursor == cursor,
            f"{label}: empty page cursor differs from the incoming cursor",
            (page_cursor, cursor),
        )
        need(
            feed.get("complete") is True,
            f"{label}: empty page claims incompletion; paging cannot progress",
            feed,
        )
    if limit is not None:
        need(len(rows) <= limit, f"{label}: page exceeds the requested row limit", (len(rows), limit))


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
    unregistered = ctx.endpoints.unregistered_device_id or str(uuid.uuid4())
    unregistered_token = ctx.endpoints.unregistered_token or ctx.endpoints.token
    unregistered_refusal = expect_refusal(
        ctx.request(
            "storage", "open_upload", unregistered_token,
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
    status, preflight = ctx.request(
        "sync", "inspect_devices", unregistered_token,
        device_id=unregistered,
    )
    need(
        status == 200 and preflight.get("ok") is True and isinstance(preflight.get("devices"), list)
        and "rows" not in preflight and "recoveryKey" not in preflight and "allowanceBytes" not in preflight,
        "registration preflight was not narrow device inventory",
        (status, preflight),
    )
    unregistered_export = expect_refusal(
        ctx.request("sync", "export", unregistered_token, device_id=unregistered, cursor=0),
        403,
        "device_not_registered",
        "unregistered device reached full export",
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
    status, inspected = ctx.request("sync", "inspect_devices", ctx.endpoints.token)
    need(
        status == 200 and any(row.get("deviceId") == ctx.device_id for row in inspected.get("devices", [])),
        "post-registration device inspection omitted the device",
        (status, inspected),
    )
    status, exported = ctx.request("sync", "export", ctx.endpoints.token, cursor=0)
    need(status == 200 and isinstance(exported.get("storedBytes"), int), "initial export accounting failed", (status, exported))
    ctx.initial_stored_bytes = exported["storedBytes"]
    return {
        "unregisteredRefusal": unregistered_refusal,
        "registrationPreflight": True,
        "unregisteredExportRefusal": unregistered_export,
        "postRegistrationInspection": True,
        "exactRetry": retry_status == 200,
        "alteredConflict": conflict,
    }


def case_write_shape_rules(ctx):
    ciphertext = base64.b64encode(b"\x4c" * 40).decode()
    item_missing_manifest = expect_refusal(
        ctx.request(
            "sync", "write", ctx.endpoints.token,
            opId=str(uuid.uuid4()),
            targetKind="item",
            targetId=str(uuid.uuid4()),
            writeKind="upsert",
            baseRevision=None,
            ciphertext=ciphertext,
        ),
        400,
        "invalid_request",
        "item upsert without a manifest was accepted",
    )
    collection_with_manifest = expect_refusal(
        ctx.request(
            "sync", "write", ctx.endpoints.token,
            opId=str(uuid.uuid4()),
            targetKind="collection",
            targetId=str(uuid.uuid4()),
            writeKind="upsert",
            baseRevision=None,
            ciphertext=ciphertext,
            manifestId=str(uuid.uuid4()),
        ),
        400,
        "invalid_request",
        "collection write with a manifest was accepted",
    )
    delete_with_manifest = expect_refusal(
        ctx.request(
            "sync", "write", ctx.endpoints.token,
            opId=str(uuid.uuid4()),
            targetKind="item",
            targetId=str(uuid.uuid4()),
            writeKind="delete",
            baseRevision=None,
            ciphertext=ciphertext,
            manifestId=str(uuid.uuid4()),
        ),
        400,
        "invalid_request",
        "delete write with a manifest was accepted",
    )
    excessive_feed_limit = expect_refusal(
        ctx.request("sync", "feed", ctx.endpoints.token, cursor=0, limit=51),
        400,
        "invalid_request",
        "feed limit above the protocol maximum was accepted",
    )
    return {
        "itemMissingManifest": item_missing_manifest,
        "collectionWithManifest": collection_with_manifest,
        "deleteWithManifest": delete_with_manifest,
        "excessiveFeedLimit": excessive_feed_limit,
    }


def case_invalid_base64(ctx):
    vectors = json.loads((ROOT / "docs/specs/library-sync-vectors.json").read_text())
    invalid_vectors = [vector for vector in vectors["canonicalBase64"] if not vector["valid"]]
    need(len(invalid_vectors) == 7, "canonical vector corpus no longer has the expected invalid set", len(invalid_vectors))
    refusals = []
    for vector in invalid_vectors:
        refusals.append(expect_refusal(
            ctx.request(
                "sync", "write", ctx.endpoints.token,
                opId=str(uuid.uuid4()),
                targetKind="item",
                targetId=ctx.item_id,
                writeKind="upsert",
                baseRevision=None,
                ciphertext=vector["input"],
                manifestId=str(uuid.uuid4()),
            ),
            400,
            "invalid_request",
            f"noncanonical base64 reached admission: {vector['name']}",
        ))
    return {"refusals": refusals, "vectorCount": len(refusals)}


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
    status, added_retry = ctx.request(
        "storage", "add_chunks", ctx.endpoints.token,
        manifestId=ctx.manifest_id,
        chunks=[{"chunkId": ctx.chunk_id, "sealedBytes": len(ctx.sealed)}],
    )
    need(status == 200 and added_retry.get("inserted") == 0, "add_chunks idempotent retry differed", (added, added_retry))
    declaration_conflict = expect_refusal(
        ctx.request(
            "storage", "add_chunks", ctx.endpoints.token,
            manifestId=ctx.manifest_id,
            chunks=[{"chunkId": ctx.chunk_id, "sealedBytes": len(ctx.sealed) + 1}],
        ),
        409,
        "operation_conflict",
        "conflicting chunk byte declaration was accepted",
    )
    overflow = expect_refusal(
        ctx.request(
            "storage", "add_chunks", ctx.endpoints.token,
            manifestId=ctx.manifest_id,
            chunks=[{"chunkId": secrets.token_hex(32), "sealedBytes": len(ctx.sealed)}],
        ),
        409,
        "manifest_overflow",
        "chunk declaration beyond expectedChunks was accepted",
    )
    status, signed = ctx.request(
        "storage", "sign_upload", ctx.endpoints.token,
        manifestId=ctx.manifest_id,
        chunkId=ctx.chunk_id,
    )
    need(status == 200 and signed.get("alreadyPresent") is False and signed.get("url"), "sign_upload failed", (status, {k: v for k, v in signed.items() if k != "url"}))
    premature = expect_refusal(
        ctx.request(
            "storage", "complete_chunk", ctx.endpoints.token,
            manifestId=ctx.manifest_id,
            chunkId=ctx.chunk_id,
        ),
        409,
        "upload_incomplete",
        "missing object was accepted as complete",
    )
    interrupted_put_retried = "not_applicable"
    if ctx.control and hasattr(ctx.control, "cut_chunk_object_once"):
        ctx.control.cut_chunk_object_once(ctx.user_id, ctx.chunk_id)
        cut = False
        try:
            object_request("PUT", signed["url"], ctx.sealed, headers={"x-test-cut-once": "1"})
        except (urllib.error.URLError, TimeoutError, ConnectionError, http.client.HTTPException):
            cut = True
        need(cut, "simulated object-upload cut did not fail the first PUT")
        need(not ctx.control.chunk_object_exists(ctx.user_id, ctx.chunk_id), "cut PUT left a partial object")
        interrupted_put_retried = True
    partial_refusal = "not_applicable"
    if ctx.control and hasattr(ctx.control, "write_chunk_object"):
        ctx.control.write_chunk_object(ctx.user_id, ctx.chunk_id, ctx.sealed[:12])
        partial_refusal = expect_refusal(
            ctx.request(
                "storage", "complete_chunk", ctx.endpoints.token,
                manifestId=ctx.manifest_id,
                chunkId=ctx.chunk_id,
            ),
            409,
            "upload_incomplete",
            "partially landed object was accepted as complete",
        )
    premature_commit = expect_refusal(
        ctx.request(
            "storage", "commit_upload", ctx.endpoints.token,
            manifestId=ctx.manifest_id,
        ),
        409,
        "upload_incomplete",
        "incomplete upload committed",
    )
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
    status, committed_retry = ctx.request(
        "storage", "commit_upload", ctx.endpoints.token,
        manifestId=ctx.manifest_id,
    )
    need(status == 200 and committed_retry == committed, "commit_upload exact retry differed", (committed, committed_retry))
    status, download = ctx.request(
        "storage", "sign_download", ctx.endpoints.token,
        chunkId=ctx.chunk_id,
    )
    need(status == 200 and download.get("sealedBytes") == len(ctx.sealed) and download.get("url"), "sign_download failed", (status, {k: v for k, v in download.items() if k != "url"}))
    get_status, got, _ = object_request("GET", download["url"])
    need(get_status == 200 and got == ctx.sealed, "signed object GET bytes differed", {"status": get_status, "bytes": len(got)})
    return {
        "sealedBytes": len(ctx.sealed),
        "declarationConflict": declaration_conflict,
        "declarationIdempotentRetry": True,
        "manifestOverflowRefusal": overflow,
        "incompleteRefusal": premature,
        "interruptedPutRetried": interrupted_put_retried,
        "partialObjectRefusal": partial_refusal,
        "prematureCommitRefusal": premature_commit,
        "objectRoundTrip": True,
        "completionExactRetry": True,
        "commitExactRetry": True,
    }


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
    uppercase_body = dict(
        write_body,
        opId=write_body["opId"].upper(),
        targetId=write_body["targetId"].upper(),
        manifestId=write_body["manifestId"].upper(),
    )
    status, written = ctx.request("sync", "write", ctx.endpoints.token, **uppercase_body)
    revision = written.get("serverRevision")
    need(
        status == 200 and written.get("outcome") == "applied" and isinstance(revision, int) and revision > 0,
        "sync write failed",
        (status, written),
    )
    ctx.server_revision = revision
    status, retry = ctx.request("sync", "write", ctx.endpoints.token, **write_body)
    need(status == 200 and retry == written, "sync write exact retry differed", (written, retry))
    ctx.initial_write_body = dict(write_body)
    altered = dict(write_body, ciphertext=base64.b64encode(b"S" * 40).decode())
    conflict = expect_refusal(
        ctx.request("sync", "write", ctx.endpoints.token, **altered),
        409,
        "operation_conflict",
        "altered sync write reuse was accepted",
    )
    status, feed = ctx.request("sync", "feed", ctx.endpoints.token, cursor=0, limit=50)
    need_wellformed_feed_page(status, feed, 0, 50, "write-feed first page")
    rows = feed.get("rows") if isinstance(feed, dict) else None
    need(status == 200 and isinstance(rows, list), "feed failed", (status, feed))
    matching = [row for row in rows if row.get("targetId") == ctx.item_id]
    need(len(matching) == 1 and matching[0].get("ciphertext") == ctx.record_ciphertext, "feed did not return exact ciphertext", matching)
    need(matching[0].get("serverRevision") == ctx.server_revision, "feed revision differed", matching[0])
    status, continuation = ctx.request("sync", "feed", ctx.endpoints.token, cursor=ctx.server_revision, limit=50)
    need_wellformed_feed_page(status, continuation, ctx.server_revision, 50, "write-feed continuation")
    need(
        status == 200 and continuation.get("complete") is True and continuation.get("rows") == [],
        "feed cursor continuation was not empty and complete",
        (status, continuation),
    )
    return {
        "serverRevisionPositive": True,
        "uppercaseUuidExactRetry": True,
        "feedRow": True,
        "alteredConflict": conflict,
    }


def case_device_rename_revoke(ctx):
    second_device = str(uuid.uuid4())
    second_token = ctx.pair_device(second_device)
    status, registered = ctx.request(
        "sync", "register_device", second_token,
        deviceId=second_device,
        labelCiphertext=DEVICE_LABEL,
    )
    need(status == 200 and registered.get("registered") is True, "second-device registration failed", (status, registered))
    third_device = str(uuid.uuid4())
    third_token = ctx.pair_device(third_device)
    status, third_registered = ctx.request(
        "sync", "register_device", third_token,
        deviceId=third_device,
        labelCiphertext=DEVICE_LABEL,
    )
    need(status == 200 and third_registered.get("registered") is True, "third-device registration failed", (status, third_registered))

    caller_mutation_op = str(uuid.uuid4())
    caller_mutation_label = base64.b64encode(b"\x45" * 40).decode()
    caller_mutation_body = dict(
        opId=caller_mutation_op,
        targetDeviceId=third_device,
        labelCiphertext=caller_mutation_label,
    )
    status, caller_mutation = ctx.request(
        "sync", "rename_device", second_token,
        device_id=second_device,
        **caller_mutation_body,
    )
    need(status == 200 and caller_mutation.get("outcome") == "renamed", "second-device mutation failed", (status, caller_mutation))
    status, active_replay = ctx.request(
        "sync", "rename_device", second_token,
        device_id=second_device,
        **caller_mutation_body,
    )
    need(status == 200 and active_replay.get("outcome") == "replayed", "active second-device exact retry differed", (status, active_replay))

    rename_op = str(uuid.uuid4())
    renamed_label = base64.b64encode(b"\x43" * 40).decode()
    rename_body = dict(opId=rename_op, targetDeviceId=second_device, labelCiphertext=renamed_label)
    status, renamed = ctx.request("sync", "rename_device", ctx.endpoints.token, **rename_body)
    need(status == 200 and renamed.get("outcome") == "renamed", "device rename failed", (status, renamed))
    status, rename_retry = ctx.request("sync", "rename_device", ctx.endpoints.token, **rename_body)
    need(status == 200 and rename_retry.get("outcome") == "replayed", "device rename exact retry differed", (renamed, rename_retry))
    altered_rename = expect_refusal(
        ctx.request(
            "sync", "rename_device", ctx.endpoints.token,
            opId=rename_op,
            targetDeviceId=second_device,
            labelCiphertext=DEVICE_LABEL,
        ),
        409,
        "operation_conflict",
        "altered rename operation reuse was accepted",
    )

    revoke_op = str(uuid.uuid4())
    status, revoked = ctx.request(
        "sync", "revoke_device", ctx.endpoints.token,
        opId=revoke_op,
        targetDeviceId=second_device,
    )
    need(status == 200 and revoked.get("outcome") == "revoked", "device revocation failed", (status, revoked))
    status, revoke_retry = ctx.request(
        "sync", "revoke_device", ctx.endpoints.token,
        opId=revoke_op,
        targetDeviceId=second_device,
    )
    need(status == 200 and revoke_retry.get("outcome") == "replayed", "device revocation exact retry differed", (revoked, revoke_retry))
    altered_revoke = expect_refusal(
        ctx.request(
            "sync", "revoke_device", ctx.endpoints.token,
            opId=revoke_op,
            targetDeviceId=ctx.device_id,
        ),
        409,
        "operation_conflict",
        "altered revocation operation reuse was accepted",
    )
    distinct_revoke = expect_refusal(
        ctx.request(
            "sync", "revoke_device", ctx.endpoints.token,
            opId=str(uuid.uuid4()),
            targetDeviceId=second_device,
        ),
        403,
        "device_revoked",
        "distinct revocation of an already revoked device was accepted",
    )
    revoked_status, revoked_error = (401, "not_signed_in") if ctx.endpoints.pairing_url else (403, "device_not_registered")
    resurrect_error = "not_signed_in" if ctx.endpoints.pairing_url else "device_revoked"
    revoked_caller = expect_refusal(
        ctx.request("sync", "feed", second_token, device_id=second_device, cursor=0),
        revoked_status,
        revoked_error,
        "revoked device retained endpoint access",
    )
    post_revocation_replay = expect_refusal(
        ctx.request(
            "sync", "rename_device", second_token,
            device_id=second_device,
            **caller_mutation_body,
        ),
        revoked_status,
        revoked_error,
        "post-revocation exact replay crossed the credential/active-device boundary",
    )
    resurrect = expect_refusal(
        ctx.request(
            "sync", "register_device", second_token,
            deviceId=second_device,
            labelCiphertext=DEVICE_LABEL,
        ),
        revoked_status,
        resurrect_error,
        "revoked device id was resurrected by registration",
    )
    return {
        "renameReplayed": True,
        "alteredRenameConflict": altered_rename,
        "revocationReplayed": True,
        "alteredRevocationConflict": altered_revoke,
        "distinctRevocationRefusal": distinct_revoke,
        "revokedCallerRefusal": revoked_caller,
        "postRevocationReplayRefusal": post_revocation_replay,
        "resurrectionRefusal": resurrect,
    }


def case_pairing_bootstrap_claim(ctx):
    malformed = expect_refusal(
        ctx.pairing_request(
            "claim_pairing",
            pairingSecret="DLP1-AAAA",
            deviceId=str(uuid.uuid4()),
            credentialHash=secrets.token_hex(32),
            claimId=str(uuid.uuid4()),
        ),
        400,
        "invalid_pairing",
        "noncanonical pairing text was accepted",
    )
    unknown_raw, unknown_text = pairing_secret()
    unknown = expect_refusal(
        ctx.pairing_request(
            "claim_pairing",
            pairingSecret=unknown_text,
            deviceId=str(uuid.uuid4()),
            credentialHash=secrets.token_hex(32),
            claimId=str(uuid.uuid4()),
        ),
        404,
        "pairing_not_found",
        "unknown pairing secret was accepted",
    )

    expired_raw, expired_text = pairing_secret()
    ctx.control.provision_pairing(ctx.user_id, hashlib.sha256(expired_raw).hexdigest(), expired=True)
    expired = expect_refusal(
        ctx.pairing_request(
            "claim_pairing",
            pairingSecret=expired_text,
            deviceId=str(uuid.uuid4()),
            credentialHash=secrets.token_hex(32),
            claimId=str(uuid.uuid4()),
        ),
        410,
        "pairing_expired",
        "expired pairing secret was accepted",
    )

    pairing_raw, pairing_text = pairing_secret()
    ctx.control.provision_pairing(ctx.user_id, hashlib.sha256(pairing_raw).hexdigest())
    device_id = str(uuid.uuid4())
    credential_raw, credential_text = device_credential_secret()
    claim_body = {
        "action": "claim_pairing",
        "pairingSecret": pairing_text,
        "deviceId": device_id,
        "credentialHash": hashlib.sha256(credential_raw).hexdigest(),
        "claimId": str(uuid.uuid4()),
    }
    upstream_status, upstream_body = post_json_dropped_after_forward(ctx.endpoints.pairing_url, claim_body, {})
    need(upstream_status == 200 and upstream_body.get("claimed") is True, "dropped bootstrap claim was not committed", (upstream_status, upstream_body))
    retry_status, retry_body = ctx.pairing_request(
        "claim_pairing",
        pairingSecret=pairing_text,
        deviceId=device_id,
        credentialHash=claim_body["credentialHash"],
        claimId=claim_body["claimId"],
    )
    need((retry_status, retry_body) == (upstream_status, upstream_body), "bootstrap claim exact retry differed", (upstream_body, retry_body))
    altered = expect_refusal(
        ctx.pairing_request(
            "claim_pairing",
            pairingSecret=pairing_text,
            deviceId=str(uuid.uuid4()),
            credentialHash=claim_body["credentialHash"],
            claimId=claim_body["claimId"],
        ),
        409,
        "operation_conflict",
        "altered bootstrap claim id reuse was accepted",
    )
    consumed = expect_refusal(
        ctx.pairing_request(
            "claim_pairing",
            pairingSecret=pairing_text,
            deviceId=str(uuid.uuid4()),
            credentialHash=secrets.token_hex(32),
            claimId=str(uuid.uuid4()),
        ),
        409,
        "pairing_consumed",
        "consumed pairing secret was claimed twice",
    )
    unregistered = expect_refusal(
        ctx.request("sync", "feed", credential_text, device_id=device_id, cursor=0),
        403,
        "device_not_registered",
        "claimed credential synchronized before device registration",
    )
    status, registered = ctx.request(
        "sync", "register_device", credential_text,
        deviceId=device_id,
        labelCiphertext=DEVICE_LABEL,
    )
    need(status == 200 and registered.get("registered") is True, "claimed credential could not register its device", (status, registered))
    mismatch = expect_refusal(
        ctx.request("sync", "feed", credential_text, device_id=ctx.device_id, cursor=0),
        403,
        "device_credential_mismatch",
        "device credential authenticated a different device id",
    )
    race_raw, race_text = pairing_secret()
    ctx.control.provision_pairing(ctx.user_id, hashlib.sha256(race_raw).hexdigest())
    race_bodies = []
    for _ in range(2):
        race_credential_raw, _race_credential_text = device_credential_secret()
        race_bodies.append({
            "action": "claim_pairing",
            "pairingSecret": race_text,
            "deviceId": str(uuid.uuid4()),
            "credentialHash": hashlib.sha256(race_credential_raw).hexdigest(),
            "claimId": str(uuid.uuid4()),
        })
    race_start = threading.Barrier(2)

    def race_claim(body):
        race_start.wait()
        return ctx.pairing_request(**body)

    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as executor:
        race_results = list(executor.map(race_claim, race_bodies))
    race_success = [result for result in race_results if result[0] == 200]
    race_consumed = [
        result for result in race_results
        if result[0] == 409 and result[1].get("error") == "pairing_consumed"
    ]
    need(len(race_success) == 1 and len(race_consumed) == 1, "concurrent pairing claims did not serialize to exactly one winner", race_results)

    return {
        "malformed": malformed,
        "unknown": unknown,
        "expired": expired,
        "droppedCommitExactRetry": True,
        "concurrentClaimExactlyOneWinner": True,
        "alteredConflict": altered,
        "consumed": consumed,
        "unregistered": unregistered,
        "registeredAfterClaim": True,
        "credentialMismatch": mismatch,
    }


def case_pairing_rotation_revocation(ctx):
    pairing_raw, pairing_text = pairing_secret()
    create_body = {
        "action": "create_pairing",
        "deviceId": ctx.device_id,
        "opId": str(uuid.uuid4()),
        "pairingHash": hashlib.sha256(pairing_raw).hexdigest(),
    }
    status, created = ctx.pairing_request(
        "create_pairing", ctx.endpoints.token,
        deviceId=ctx.device_id,
        opId=create_body["opId"],
        pairingHash=create_body["pairingHash"],
    )
    need(status == 200 and created.get("expiresAt"), "additional pairing creation failed", (status, created))
    retry_status, retry = ctx.pairing_request(
        "create_pairing", ctx.endpoints.token,
        deviceId=ctx.device_id,
        opId=create_body["opId"],
        pairingHash=create_body["pairingHash"],
    )
    need((retry_status, retry) == (status, created), "pairing creation exact retry differed", (created, retry))
    altered_create = expect_refusal(
        ctx.pairing_request(
            "create_pairing", ctx.endpoints.token,
            deviceId=ctx.device_id,
            opId=create_body["opId"],
            pairingHash=secrets.token_hex(32),
        ),
        409,
        "operation_conflict",
        "altered pairing creation operation reuse was accepted",
    )

    device_id = str(uuid.uuid4())
    credential_raw, credential_text = device_credential_secret()
    status, claimed = ctx.pairing_request(
        "claim_pairing",
        pairingSecret=pairing_text,
        deviceId=device_id,
        credentialHash=hashlib.sha256(credential_raw).hexdigest(),
        claimId=str(uuid.uuid4()),
    )
    need(status == 200 and claimed.get("claimed") is True and valid_uuid_text(claimed.get("memberId")), "additional pairing claim failed", (status, claimed))
    status, registered = ctx.request(
        "sync", "register_device", credential_text,
        deviceId=device_id,
        labelCiphertext=DEVICE_LABEL,
    )
    need(status == 200 and registered.get("registered") is True, "rotation device registration failed", (status, registered))

    next_raw, next_text = device_credential_secret()
    rotate_body = {
        "action": "rotate_credential",
        "deviceId": device_id,
        "opId": str(uuid.uuid4()),
        "nextCredentialHash": hashlib.sha256(next_raw).hexdigest(),
    }
    upstream_status, upstream_body = post_json_dropped_after_forward(
        ctx.endpoints.pairing_url,
        rotate_body,
        {"authorization": f"Bearer {credential_text}"},
    )
    need(upstream_status == 200 and upstream_body.get("rotated") is True, "dropped rotation was not committed", (upstream_status, upstream_body))
    retry_status, retry_body = ctx.pairing_request(
        "rotate_credential", next_text,
        deviceId=device_id,
        opId=rotate_body["opId"],
        nextCredentialHash=rotate_body["nextCredentialHash"],
    )
    need((retry_status, retry_body) == (upstream_status, upstream_body), "rotation exact retry with next credential differed", (upstream_body, retry_body))
    old_refusal = expect_refusal(
        ctx.request("sync", "feed", credential_text, device_id=device_id, cursor=0),
        401,
        "not_signed_in",
        "replaced credential still authenticated",
    )
    altered_rotation = expect_refusal(
        ctx.pairing_request(
            "rotate_credential", next_text,
            deviceId=device_id,
            opId=rotate_body["opId"],
            nextCredentialHash=secrets.token_hex(32),
        ),
        409,
        "operation_conflict",
        "altered rotation operation reuse was accepted",
    )

    renewal_raw, renewal_text = device_credential_secret()
    renewal_op = str(uuid.uuid4())
    renewal_hash = hashlib.sha256(renewal_raw).hexdigest()
    premature_status, premature = ctx.pairing_request(
        "rotate_credential", renewal_text,
        deviceId=device_id,
        opId=renewal_op,
        nextCredentialHash=renewal_hash,
    )
    need((premature_status, premature.get("error")) == (401, "not_signed_in"), "unreached rotation was authenticated by its next credential", (premature_status, premature))
    status, renewed = ctx.pairing_request(
        "rotate_credential", next_text,
        deviceId=device_id,
        opId=renewal_op,
        nextCredentialHash=renewal_hash,
    )
    need(status == 200 and renewed.get("rotated") is True, "fallback rotation with previous credential failed", (status, renewed))
    status, feed = ctx.request("sync", "feed", renewal_text, device_id=device_id, cursor=0, limit=1)
    need(status == 200, "renewed credential did not authenticate", (status, feed))
    need_wellformed_feed_page(status, feed, 0, 1, "renewal feed page")

    revoke_op = str(uuid.uuid4())
    status, revoked = ctx.request(
        "sync", "revoke_device", ctx.endpoints.token,
        opId=revoke_op,
        targetDeviceId=device_id,
    )
    need(status == 200 and revoked.get("outcome") == "revoked", "rotation device revocation failed", (status, revoked))
    revoked_refusal = expect_refusal(
        ctx.request("sync", "feed", renewal_text, device_id=device_id, cursor=0),
        401,
        "not_signed_in",
        "revoked device credential still authenticated",
    )
    return {
        "createExactRetry": True,
        "alteredCreateConflict": altered_create,
        "droppedRotationExactRetry": True,
        "oldCredentialRefusal": old_refusal,
        "alteredRotationConflict": altered_rotation,
        "unreachedNextCredentialRefused": True,
        "previousCredentialFallback": True,
        "revokedCredentialRefusal": revoked_refusal,
    }


def case_recovery_key_exact_retry(ctx):
    first_ciphertext = base64.b64encode(b"\x44" * 40).decode()
    first_op = str(uuid.uuid4())
    first_body = dict(opId=first_op, ciphertext=first_ciphertext)
    status, stored = ctx.request("sync", "put_recovery_key", ctx.endpoints.token, **first_body)
    need(status == 200 and stored.get("outcome") == "inserted", "initial recovery-key write failed", (status, stored))
    status, retry = ctx.request("sync", "put_recovery_key", ctx.endpoints.token, **first_body)
    need(status == 200 and retry == stored, "initial recovery-key exact retry differed", (stored, retry))
    altered = expect_refusal(
        ctx.request(
            "sync", "put_recovery_key", ctx.endpoints.token,
            opId=first_op,
            ciphertext=base64.b64encode(b"\x45" * 40).decode(),
        ),
        409,
        "operation_conflict",
        "altered recovery-key operation reuse was accepted",
    )
    replacement_op = str(uuid.uuid4())
    replacement_body = dict(
        opId=replacement_op,
        ciphertext=base64.b64encode(b"\x46" * 40).decode(),
    )
    status, replaced = ctx.request("sync", "put_recovery_key", ctx.endpoints.token, **replacement_body)
    need(status == 200 and replaced.get("outcome") == "replaced", "recovery-key replacement failed", (status, replaced))
    status, replacement_retry = ctx.request("sync", "put_recovery_key", ctx.endpoints.token, **replacement_body)
    need(status == 200 and replacement_retry == replaced, "replacement recovery-key exact retry differed", (replaced, replacement_retry))
    return {"initialExactRetry": True, "alteredConflict": altered, "replacementExactRetry": True}


def case_compare_write_conflict_and_advance(ctx):
    need(ctx.server_revision and ctx.manifest_id, "initial sync write did not establish state")
    stale_ciphertext = base64.b64encode(b"\x47" * 40).decode()
    stale_body = dict(
        opId=str(uuid.uuid4()),
        targetKind="item",
        targetId=ctx.item_id,
        writeKind="upsert",
        baseRevision=None,
        ciphertext=stale_ciphertext,
        manifestId=ctx.manifest_id,
    )
    status, stale = ctx.request("sync", "write", ctx.endpoints.token, **stale_body)
    need(
        status == 200 and stale.get("outcome") == "conflict" and "serverRevision" in stale and stale.get("serverRevision") is None,
        "stale compare-write was not a durable conflict outcome",
        (status, stale),
    )
    status, stale_retry = ctx.request("sync", "write", ctx.endpoints.token, **stale_body)
    need(status == 200 and stale_retry == stale, "stale compare-write exact retry differed", (stale, stale_retry))

    advanced_ciphertext = base64.b64encode(b"\x48" * 40).decode()
    advance_body = dict(
        opId=str(uuid.uuid4()),
        targetKind="item",
        targetId=ctx.item_id,
        writeKind="upsert",
        baseRevision=ctx.server_revision,
        ciphertext=advanced_ciphertext,
        manifestId=ctx.manifest_id,
    )
    status, advanced = ctx.request("sync", "write", ctx.endpoints.token, **advance_body)
    revision = advanced.get("serverRevision")
    need(
        status == 200 and advanced.get("outcome") == "applied" and isinstance(revision, int) and revision > ctx.server_revision,
        "correct compare-write did not advance",
        (status, advanced),
    )
    status, advance_retry = ctx.request("sync", "write", ctx.endpoints.token, **advance_body)
    need(status == 200 and advance_retry == advanced, "correct compare-write exact retry differed", (advanced, advance_retry))
    altered = expect_refusal(
        ctx.request(
            "sync", "write", ctx.endpoints.token,
            **dict(advance_body, ciphertext=base64.b64encode(b"\x49" * 40).decode()),
        ),
        409,
        "operation_conflict",
        "altered advancing write operation reuse was accepted",
    )
    old_revision = ctx.server_revision
    ctx.server_revision = revision
    ctx.record_ciphertext = advanced_ciphertext
    status, feed = ctx.request("sync", "feed", ctx.endpoints.token, cursor=old_revision, limit=50)
    need_wellformed_feed_page(status, feed, old_revision, 50, "compare-write advance page")
    rows = feed.get("rows") if isinstance(feed, dict) else None
    matching = [row for row in rows or [] if row.get("targetId") == ctx.item_id]
    need(
        status == 200 and len(matching) == 1 and matching[0].get("ciphertext") == advanced_ciphertext
        and matching[0].get("serverRevision") == revision and matching[0].get("tombstoned") is False,
        "feed did not expose the advanced compare-write exactly",
        (status, feed),
    )
    return {"staleConflictExactRetry": True, "advancedExactRetry": True, "alteredConflict": altered, "feedAdvanced": True}



def case_feed_byte_budget(ctx):
    large_ids = []
    large_revisions = []
    large_size = 500_000
    for index in range(17):
        plaintext = index.to_bytes(4, "big") + b"\x4e" * (large_size - 4)
        body = dict(
            opId=str(uuid.uuid4()),
            targetKind="collection",
            targetId=str(uuid.uuid4()),
            writeKind="upsert",
            baseRevision=None,
            ciphertext=base64.b64encode(plaintext).decode(),
        )
        status, response = ctx.request("sync", "write", ctx.endpoints.token, **body)
        need(status == 200 and response.get("outcome") == "applied", "byte-budget fixture write failed", (index, status, response))
        large_ids.append(body["targetId"])
        large_revisions.append(response["serverRevision"])

    status, first = ctx.request("sync", "feed", ctx.endpoints.token, cursor=0, limit=50)
    need(status == 200, "byte-budget first feed page failed", (status, first))
    need_wellformed_feed_page(status, first, 0, 50, "byte-budget first page")
    rows = first.get("rows", [])
    large_rows = [row for row in rows if row.get("targetId") in large_ids]
    byte_total = sum(len(base64.b64decode(row["ciphertext"], validate=True)) for row in rows)
    need(
        len(large_rows) == 16 and first.get("complete") is False,
        "byte-budget page did not stop before the seventeenth large row",
        {"largeRows": len(large_rows), "complete": first.get("complete"), "bytes": byte_total},
    )
    need(first.get("cursor") == large_rows[-1].get("serverRevision"), "byte-budget cursor was not the last returned revision", first.get("cursor"))
    need(byte_total <= 8 * 1024 * 1024, "byte-budget page exceeded 8 MiB", byte_total)
    need(byte_total + large_size > 8 * 1024 * 1024, "byte-budget page had room for another large row", byte_total)

    status, continuation = ctx.request(
        "sync", "feed", ctx.endpoints.token,
        cursor=first["cursor"],
        limit=50,
    )
    need(status == 200, "byte-budget continuation failed", (status, continuation))
    need_wellformed_feed_page(status, continuation, first["cursor"], 50, "byte-budget continuation")
    continuation_rows = continuation.get("rows", [])
    need(
        continuation.get("complete") is True
        and len(continuation_rows) == 1
        and continuation_rows[0].get("targetId") == large_ids[16],
        "byte-budget continuation did not expose exactly the remaining large row",
        (status, continuation),
    )
    return {
        "firstPageRows": len(rows),
        "firstPageLargeRows": len(large_rows),
        "firstPageDecodedBytes": byte_total,
        "continuationRows": len(continuation_rows),
        "complete": continuation.get("complete") is True,
    }


def case_delete_tombstone_exact_retry(ctx):
    need(ctx.server_revision and ctx.record_ciphertext, "advanced sync write did not establish state")
    prior_revision = ctx.server_revision
    delete_body = dict(
        opId=str(uuid.uuid4()),
        targetKind="item",
        targetId=ctx.item_id,
        writeKind="delete",
        baseRevision=prior_revision,
        ciphertext=ctx.record_ciphertext,
    )
    status, deleted = ctx.request("sync", "write", ctx.endpoints.token, **delete_body)
    revision = deleted.get("serverRevision")
    need(
        status == 200 and deleted.get("outcome") == "applied" and isinstance(revision, int) and revision > prior_revision,
        "delete compare-write failed",
        (status, deleted),
    )
    status, retry = ctx.request("sync", "write", ctx.endpoints.token, **delete_body)
    need(status == 200 and retry == deleted, "delete exact retry differed", (deleted, retry))
    status, feed = ctx.request("sync", "feed", ctx.endpoints.token, cursor=prior_revision, limit=50)
    need_wellformed_feed_page(status, feed, prior_revision, 50, "tombstone feed page")
    rows = feed.get("rows") if isinstance(feed, dict) else None
    matching = [row for row in rows or [] if row.get("targetId") == ctx.item_id]
    need(
        status == 200 and len(matching) == 1 and matching[0].get("tombstoned") is True
        and matching[0].get("serverRevision") == revision and matching[0].get("ciphertext") == ctx.record_ciphertext,
        "feed did not expose exact tombstone evidence",
        (status, feed),
    )
    stale_upsert_body = dict(
        opId=str(uuid.uuid4()),
        targetKind="item",
        targetId=ctx.item_id,
        writeKind="upsert",
        baseRevision=prior_revision,
        ciphertext=base64.b64encode(b"\x4a" * 40).decode(),
        manifestId=ctx.manifest_id,
    )
    status, stale_upsert = ctx.request("sync", "write", ctx.endpoints.token, **stale_upsert_body)
    need(
        status == 200 and stale_upsert.get("outcome") == "conflict" and "serverRevision" in stale_upsert and stale_upsert.get("serverRevision") is None,
        "stale post-delete upsert was not a durable conflict outcome",
        (status, stale_upsert),
    )
    ctx.server_revision = revision
    return {"deleteExactRetry": True, "tombstoneFeed": True, "stalePostDeleteConflict": True}


def case_concurrent_compare_writes(ctx):
    base_revision = ctx.server_revision
    bodies = []
    for label in (b"a", b"b"):
        bodies.append({
            "opId": str(uuid.uuid4()),
            "targetKind": "item",
            "targetId": ctx.item_id,
            "writeKind": "upsert",
            "baseRevision": base_revision,
            "ciphertext": base64.b64encode(secrets.token_bytes(48) + label).decode(),
            "manifestId": ctx.manifest_id,
        })

    start = threading.Barrier(2)

    def submit(body):
        start.wait()
        return ctx.request("sync", "write", ctx.endpoints.token, **body)

    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as executor:
        results = list(executor.map(submit, bodies))
    need(all(status == 200 for status, _ in results), "concurrent compare-write transport failed", results)
    outcomes = [body.get("outcome") for _, body in results]
    need(sorted(outcomes) == ["applied", "conflict"], "concurrent compare-write did not produce exactly one winner", results)
    winner = next(body for _, body in results if body.get("outcome") == "applied")
    conflict = next(body for _, body in results if body.get("outcome") == "conflict")
    need(
        isinstance(winner.get("serverRevision"), int) and winner["serverRevision"] > base_revision and conflict.get("serverRevision") is None,
        "concurrent compare-write revisions were incorrect",
        results,
    )
    ctx.server_revision = winner["serverRevision"]
    winning_request = next(body for body, (_, response) in zip(bodies, results) if response.get("outcome") == "applied")
    ctx.record_ciphertext = winning_request["ciphertext"]
    return {"winnerServerRevision": ctx.server_revision, "outcomes": outcomes}



def case_recompaction_generations(ctx):
    need(len(ctx.sealed) == 64 and ctx.server_revision, "live chunk fixture did not establish state")

    missing_op = str(uuid.uuid4())
    status, missing_sign = ctx.request(
        "storage", "sign_rewrite", ctx.endpoints.token,
        opId=missing_op,
        chunkId=ctx.chunk_id,
        sealedBytes=43,
    )
    need(status == 200 and missing_sign.get("objectKey"), "missing-object rewrite signing failed", (status, missing_sign))
    need(
        missing_sign["objectKey"].endswith(f"/rewrite/{missing_op}") and missing_sign.get("declaredSealedBytes") == 43,
        "rewrite object key/shape differed",
        missing_sign,
    )
    status, missing_sign_retry = ctx.request(
        "storage", "sign_rewrite", ctx.endpoints.token,
        opId=missing_op,
        chunkId=ctx.chunk_id,
        sealedBytes=43,
    )
    need(
        status == 200 and missing_sign_retry.get("objectKey") == missing_sign["objectKey"]
        and missing_sign_retry.get("declaredSealedBytes") == 43,
        "rewrite signing exact retry differed",
        (missing_sign, missing_sign_retry),
    )
    missing_refusal = expect_refusal(
        ctx.request("storage", "complete_rewrite", ctx.endpoints.token, opId=missing_op, chunkId=ctx.chunk_id),
        409,
        "rewrite_incomplete",
        "missing rewrite object was accepted",
    )
    missing_cancelled = expect_refusal(
        ctx.request("storage", "complete_rewrite", ctx.endpoints.token, opId=missing_op, chunkId=ctx.chunk_id),
        409,
        "rewrite_cancelled",
        "cancelled missing rewrite completion was not stable",
    )

    wrong_op = str(uuid.uuid4())
    status, wrong_sign = ctx.request(
        "storage", "sign_rewrite", ctx.endpoints.token,
        opId=wrong_op,
        chunkId=ctx.chunk_id,
        sealedBytes=44,
    )
    need(status == 200 and wrong_sign.get("url"), "wrong-size rewrite signing failed", (status, wrong_sign))
    put_status, _, _ = object_request("PUT", wrong_sign["url"], b"w" * 43)
    need(200 <= put_status < 300, "wrong-size rewrite object PUT failed", put_status)
    wrong_size = expect_refusal(
        ctx.request("storage", "complete_rewrite", ctx.endpoints.token, opId=wrong_op, chunkId=ctx.chunk_id),
        409,
        "rewrite_size_conflict",
        "wrong-sized rewrite object was accepted",
    )
    wrong_cancelled = expect_refusal(
        ctx.request("storage", "complete_rewrite", ctx.endpoints.token, opId=wrong_op, chunkId=ctx.chunk_id),
        409,
        "rewrite_cancelled",
        "cancelled wrong-size rewrite completion was not stable",
    )

    valid_op = str(uuid.uuid4())
    rewrite_bytes = b"r" * 43
    status, valid_sign = ctx.request(
        "storage", "sign_rewrite", ctx.endpoints.token,
        opId=valid_op,
        chunkId=ctx.chunk_id,
        sealedBytes=len(rewrite_bytes),
    )
    need(status == 200 and valid_sign.get("url"), "valid rewrite signing failed", (status, valid_sign))
    put_status, _, _ = object_request("PUT", valid_sign["url"], rewrite_bytes)
    need(200 <= put_status < 300, "valid rewrite object PUT failed", put_status)
    status, completed = ctx.request(
        "storage", "complete_rewrite", ctx.endpoints.token,
        opId=valid_op,
        chunkId=ctx.chunk_id,
    )
    need(status == 200 and completed.get("completed") is True and completed.get("sealedBytes") == len(rewrite_bytes), "valid rewrite completion failed", (status, completed))
    status, completed_retry = ctx.request(
        "storage", "complete_rewrite", ctx.endpoints.token,
        opId=valid_op,
        chunkId=ctx.chunk_id,
    )
    need(status == 200 and completed_retry == completed, "rewrite completion exact retry differed", (completed, completed_retry))
    status, download = ctx.request("storage", "sign_download", ctx.endpoints.token, chunkId=ctx.chunk_id)
    need(status == 200 and download.get("sealedBytes") == len(rewrite_bytes), "rewritten download metadata differed", (status, download))
    get_status, got, _ = object_request("GET", download["url"])
    need(get_status == 200 and got == rewrite_bytes, "rewritten object bytes differed", {"status": get_status, "bytes": len(got)})
    ctx.sealed = rewrite_bytes
    return {
        "missingIncompleteRefusal": missing_refusal,
        "missingCancelledRefusal": missing_cancelled,
        "wrongSizeRefusal": wrong_size,
        "wrongCancelledRefusal": wrong_cancelled,
        "completionExactRetry": True,
        "rewrittenRoundTrip": True,
        "sealedBytes": len(rewrite_bytes),
    }


def case_response_loss_exact_retry(ctx):
    write_body = dict(
        opId=str(uuid.uuid4()),
        targetKind="collection",
        targetId=str(uuid.uuid4()),
        writeKind="upsert",
        baseRevision=None,
        ciphertext=base64.b64encode(b"\x4b" * 40).decode(),
    )
    forwarded_body = dict(write_body, action="write", deviceId=ctx.device_id)
    dropped_status, dropped_response = post_json_dropped_after_forward(
        ctx.endpoints.sync_url,
        forwarded_body,
        {"authorization": f"Bearer {ctx.endpoints.token}"},
    )
    revision = dropped_response.get("serverRevision")
    need(
        dropped_status == 200 and dropped_response.get("outcome") == "applied" and isinstance(revision, int),
        "dropped-response write did not commit upstream",
        (dropped_status, dropped_response),
    )
    status, retry = ctx.request("sync", "write", ctx.endpoints.token, **write_body)
    need(status == 200 and retry == dropped_response, "response-loss exact retry differed", (dropped_response, retry))
    ctx.response_loss_collection_id = write_body["targetId"]
    return {"droppedUpstreamStatus": dropped_status, "exactRetryAfterLoss": True, "serverRevision": revision}


def case_mixed_feed_paging(ctx):
    need(ctx.response_loss_collection_id, "missing mixed-feed collection fixture")
    second_collection = str(uuid.uuid4())
    second_body = dict(
        opId=str(uuid.uuid4()),
        targetKind="collection",
        targetId=second_collection,
        writeKind="upsert",
        baseRevision=None,
        ciphertext=base64.b64encode(b"\x4d" * 40).decode(),
    )
    status, written = ctx.request("sync", "write", ctx.endpoints.token, **second_body)
    second_revision = written.get("serverRevision")
    need(status == 200 and written.get("outcome") == "applied" and isinstance(second_revision, int), "second collection write failed", (status, written))

    status, first_page = ctx.request("sync", "feed", ctx.endpoints.token, cursor=0, limit=2)
    need_wellformed_feed_page(status, first_page, 0, 2, "mixed-feed first page")
    rows = first_page.get("rows") if isinstance(first_page, dict) else None
    need(status == 200 and isinstance(rows, list) and len(rows) == 2, "first mixed feed page shape differed", (status, first_page))
    kinds = [row.get("targetKind") for row in rows]
    revisions = [row.get("serverRevision") for row in rows]
    need(
        kinds == ["item", "collection"] and rows[1].get("targetId") == ctx.response_loss_collection_id
        and revisions[0] < revisions[1] and first_page.get("cursor") == revisions[1] and first_page.get("complete") is False,
        "first mixed feed page ordering/cursor/completion differed",
        first_page,
    )
    status, continuation = ctx.request("sync", "feed", ctx.endpoints.token, cursor=first_page["cursor"], limit=50)
    need_wellformed_feed_page(status, continuation, first_page["cursor"], 50, "mixed-feed continuation")
    continuation_rows = continuation.get("rows") if isinstance(continuation, dict) else None
    need(
        status == 200 and isinstance(continuation_rows, list) and len(continuation_rows) == 1
        and continuation_rows[0].get("targetKind") == "collection" and continuation_rows[0].get("targetId") == second_collection
        and continuation_rows[0].get("serverRevision") == second_revision
        and continuation.get("cursor") == second_revision and continuation.get("complete") is True,
        "mixed feed continuation differed",
        (status, continuation),
    )
    return {"firstPageKinds": kinds, "continuationComplete": True, "secondCollectionRevision": second_revision}


def case_rate_limited_exact_retry(ctx):
    need(ctx.control and ctx.initial_write_body, "missing rate control or initial write evidence")
    try:
        ctx.control.exhaust_rate(ctx.user_id, "sync_write", 300)
        refusal = expect_refusal(
            ctx.request("sync", "write", ctx.endpoints.token, **ctx.initial_write_body),
            429,
            "rate_limited",
            "exact retry inside an exhausted rate window was not rate-limited",
        )
    finally:
        ctx.control.clear_rate(ctx.user_id, "sync_write")
    status, feed = ctx.request("sync", "feed", ctx.endpoints.token, cursor=0, limit=50)
    need_wellformed_feed_page(status, feed, 0, 50, "rate-limit feed page")
    matching = [row for row in feed.get("rows", []) if row.get("targetId") == ctx.item_id]
    need(
        status == 200 and len(matching) == 1 and matching[0].get("serverRevision") == ctx.server_revision,
        "rate-limited exact retry changed feed state",
        (status, feed),
    )
    return {"rateLimitedExactRetry": refusal, "feedUnchanged": True}


EXPORT_TOP_LEVEL_KEYS = {
    "ok", "allowanceBytes", "storedBytes", "metadataBytes", "usageUpdatedAt",
    "devices", "recoveryKey", "rows", "cursor", "complete",
}
EXPORT_DEVICE_KEYS = {"deviceId", "labelCiphertext", "registeredAt", "revokedAt"}
EXPORT_RECOVERY_KEYS = {"format", "ciphertext", "createdAt", "updatedAt"}
EXPORT_ROW_KEYS = {
    "targetKind", "targetId", "recordVersion", "ciphertext",
    "tombstoned", "serverRevision", "serverUpdatedAt",
}
PLAINTEXT_KEY_PATTERN = re.compile(
    r"title|file.?name|note|search|thumbnail|plaintext|library.?key|recovery.?code|secret", re.IGNORECASE
)


def scan_forbidden_keys(value, path="$"):
    """Recursively collect key paths whose name suggests plaintext member
    content. Protocol section 8.1 permits only ciphertext and opaque
    lifecycle/quota metadata in an export answer: no plaintext titles, file
    names, notes, search text, thumbnails, library keys or recovery codes."""
    found = []
    if isinstance(value, dict):
        for key, child in value.items():
            child_path = f"{path}.{key}"
            if isinstance(key, str) and PLAINTEXT_KEY_PATTERN.search(key):
                found.append(child_path)
            found.extend(scan_forbidden_keys(child, child_path))
    elif isinstance(value, list):
        for index, child in enumerate(value):
            found.extend(scan_forbidden_keys(child, f"{path}[{index}]"))
    return found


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
    need(
        exported.get("complete") is True,
        "corpus ordering assumption broken: unpaged export must be complete within the endpoint row cap for paging comparison",
        {"rows": len(rows), "complete": exported.get("complete")},
    )

    # Metadata minimization (protocol section 8.1): the answer is ciphertext
    # and opaque lifecycle/quota metadata only. Shape assertions pin the exact
    # permitted key sets so a future adapter cannot widen exposure silently.
    unexpected_top = set(exported) - EXPORT_TOP_LEVEL_KEYS
    need(not unexpected_top, "export carried unexpected top-level metadata keys", sorted(unexpected_top))
    for row in devices:
        need(
            isinstance(row, dict) and set(row) <= EXPORT_DEVICE_KEYS,
            "export device row carried keys beyond the minimized inventory shape",
            sorted(set(row) - EXPORT_DEVICE_KEYS) if isinstance(row, dict) else row,
        )
    recovery = exported.get("recoveryKey")
    if recovery is not None:
        need(
            isinstance(recovery, dict) and set(recovery) <= EXPORT_RECOVERY_KEYS,
            "export recovery row carried keys beyond the minimized envelope shape",
            sorted(set(recovery) - EXPORT_RECOVERY_KEYS) if isinstance(recovery, dict) else recovery,
        )
    for row in rows:
        need(
            isinstance(row, dict) and set(row) <= EXPORT_ROW_KEYS,
            "export sync row carried keys beyond the sealed-row shape",
            sorted(set(row) - EXPORT_ROW_KEYS) if isinstance(row, dict) else row,
        )
    forbidden = scan_forbidden_keys(exported)
    need(not forbidden, "export carried plaintext-shaped metadata keys", forbidden)
    return {
        "storedBytes": expected_bytes,
        "devicePresent": True,
        "itemPresent": True,
        "minimizationKeysPinned": True,
    }


def case_export_paging(ctx):
    # Paging (protocol section 8.1): export rows follow the same cursor/limit
    # contract as feed. Pagination is a pure segmentation of one ordered
    # sequence — chained to completion, any page size must reconstruct the
    # same row sequence. Rows may be cut short of the row limit by the byte
    # budget, so no fixed page count is asserted; the invariant is the
    # reconstruction itself. This case runs late in the corpus because
    # meaningful paging needs the rows earlier cases accumulate; it is
    # read-only and therefore safe to order anywhere before erasure.
    def chain(limit, page_bound):
        sequence = []
        page_count = 0
        cursor = 0
        while True:
            page_count += 1
            need(page_count <= page_bound, "export paging did not terminate", {"pages": page_count, "limit": limit})
            status, page = ctx.request("sync", "export", ctx.endpoints.token, cursor=cursor, limit=limit)
            need_wellformed_feed_page(status, page, cursor, limit, f"export limit-{limit} page {page_count}")
            need(
                isinstance(page.get("devices"), list) and "storedBytes" in page,
                f"export limit-{limit} page {page_count} omitted account metadata",
                sorted(page.keys()) if isinstance(page, dict) else page,
            )
            page_rows = page.get("rows")
            need(len(page_rows) <= limit, f"export limit-{limit} page {page_count} exceeded the requested row limit", page_rows)
            sequence.extend((row.get("serverRevision"), row.get("targetId")) for row in page_rows)
            if page.get("complete") is True:
                break
            need(page_rows, f"export limit-{limit} page {page_count} was empty yet incomplete — paging cannot progress", page)
            need(page.get("cursor") != cursor, f"export limit-{limit} page {page_count} cursor did not advance", page)
            cursor = page["cursor"]
        return sequence, page_count

    single_row_chain, single_row_pages = chain(1, 500)
    need(len(single_row_chain) >= 2, "corpus ordering assumption broken: export paging needs at least two sync rows", single_row_chain)
    wide_chain, wide_pages = chain(7, len(single_row_chain) + 2)
    need(
        wide_chain == single_row_chain,
        "export paging reconstruction differed between page sizes — pagination is not a pure segmentation",
        {"singleRow": single_row_chain, "wide": wide_chain},
    )

    # Object export paging (conformance design 4.8): export_chunks keyset
    # pages must not repeat chunks, must chain truthfully to completion, and
    # signed download bytes must match the exported chunk. The quota case's
    # dedupe chunk is the byte-comparison fixture because its object is
    # guaranteed present — earlier corpus chunks may already be drained.
    need(ctx.dedupe_chunk_id and ctx.dedupe_bytes, "quota case did not stash the dedupe chunk fixture")
    exported_chunks = []
    chunk_pages = 0
    after = None
    while True:
        chunk_pages += 1
        need(chunk_pages <= 64, "export_chunks paging did not terminate", {"pages": chunk_pages})
        fields = {"limit": 1}
        if after is not None:
            fields["afterChunkId"] = after
        status, page = ctx.request("storage", "export_chunks", ctx.endpoints.token, **fields)
        need(status == 200 and isinstance(page, dict), "export_chunks page failed", (status, page))
        chunks = page.get("chunks")
        need(isinstance(chunks, list), "export_chunks omitted chunk list", page)
        need(len(chunks) <= 1, "export_chunks page exceeded the requested limit", chunks)
        need(isinstance(page.get("complete"), bool), "export_chunks completion flag missing or not boolean", page)
        for chunk in chunks:
            need(
                isinstance(chunk.get("sealedBytes"), int) and 43 <= chunk["sealedBytes"] <= 262186,
                "export_chunks row byte size outside the declared sealed-bytes domain",
                chunk,
            )
            exported_chunks.append(chunk)
        if page.get("complete") is True:
            break
        need(chunks, "export_chunks page was empty yet incomplete — paging cannot progress", page)
        need(page.get("cursor") and page.get("cursor") != after, "export_chunks cursor did not advance", page)
        after = page["cursor"]
    chunk_ids = [chunk.get("chunkId") for chunk in exported_chunks]
    need(len(chunk_ids) == len(set(chunk_ids)), "object export pages repeated a chunk", chunk_ids)
    need(
        chunk_ids == sorted(chunk_ids),
        "object export pages not in keyset order",
        chunk_ids,
    )
    dedupe_matches = [chunk for chunk in exported_chunks if chunk.get("chunkId") == ctx.dedupe_chunk_id]
    need(len(dedupe_matches) == 1, "dedupe chunk missing from object export", chunk_ids)
    need(dedupe_matches[0].get("sealedBytes") == len(ctx.dedupe_bytes), "dedupe chunk export byte count differed", dedupe_matches[0])
    need(dedupe_matches[0].get("url"), "dedupe chunk export omitted the signed download URL", {k: v for k, v in dedupe_matches[0].items() if k != "url"})
    get_status, got, _ = object_request("GET", dedupe_matches[0]["url"])
    need(
        get_status == 200 and got == ctx.dedupe_bytes,
        "signed export download bytes differed from the exported chunk",
        {"status": get_status, "bytes": len(got)},
    )
    return {
        "pagedRowsReconstructed": len(single_row_chain),
        "singleRowPages": single_row_pages,
        "widePages": wide_pages,
        "segmentationConsistent": True,
        "exportedChunks": len(chunk_ids),
        "objectExportNoRepeats": True,
        "signedBytesMatch": True,
    }


def case_cleanup_status(ctx):
    status, cleanup = ctx.request(
        "storage", "cleanup_status", ctx.endpoints.token,
        itemIds=[ctx.item_id],
    )
    expected = [{"itemId": ctx.item_id, "itemRemaining": 0}]
    need(status == 200 and cleanup.get("items") == expected, "cleanup_status array evidence differed", (status, cleanup))
    return {"items": expected}


def case_tombstone_object_cleanup(ctx):
    status, before = ctx.request(
        "storage", "cleanup_status", ctx.endpoints.token,
        itemIds=[ctx.item_id],
    )
    need(
        status == 200 and before.get("items") == [{"itemId": ctx.item_id, "itemRemaining": 0}],
        "unprepared tombstone cleanup state differed",
        (status, before),
    )
    status, first = ctx.request(
        "storage", "delete_item_chunks", ctx.endpoints.token,
        itemId=ctx.item_id,
    )
    need(
        status == 200 and first.get("prepared") == 1 and first.get("deleted") == 0 and first.get("itemRemaining") == 1,
        "tombstone cleanup did not prepare behind signed-PUT drainage",
        (status, first),
    )
    status, prepared_status = ctx.request(
        "storage", "cleanup_status", ctx.endpoints.token,
        itemIds=[ctx.item_id],
    )
    need(
        status == 200 and prepared_status.get("items") == [{"itemId": ctx.item_id, "itemRemaining": 1}],
        "prepared tombstone cleanup status differed",
        (status, prepared_status),
    )
    download_refusal = expect_refusal(
        ctx.request("storage", "sign_download", ctx.endpoints.token, chunkId=ctx.chunk_id),
        409,
        "chunk_deleting",
        "tombstone cleanup still issued a download capability during drainage",
    )
    status, feed = ctx.request("sync", "feed", ctx.endpoints.token, cursor=0, limit=50)
    need_wellformed_feed_page(status, feed, 0, 50, "cleanup feed page")
    matching = [row for row in feed.get("rows", []) if row.get("targetId") == ctx.item_id]
    need(
        status == 200 and len(matching) == 1 and matching[0].get("tombstoned") is True,
        "object cleanup preparation purged sync tombstone metadata",
        (status, feed),
    )
    return {
        "drainagePreparation": first,
        "preparedStatus": prepared_status["items"],
        "downloadCapabilityRefused": download_refusal,
        "tombstoneRetained": True,
    }


def case_quota_reservation_refusal(ctx):
    need(ctx.control, "missing control hook")
    allowance = 5_000_000_000
    quota_item = str(uuid.uuid4())
    quota_chunk = secrets.token_hex(32)

    # Ledger a self-contained minimal chunk first: the dedupe positive path
    # needs a chunk that is still ledgered at quota time, and the shared
    # corpus chunk has already been deleted by the tombstone cases.
    dedupe_bytes = b"\x44" * 43
    dedupe_item = str(uuid.uuid4())
    dedupe_chunk = secrets.token_hex(32)
    status, dedupe_opened = ctx.request(
        "storage", "open_upload", ctx.endpoints.token,
        opId=str(uuid.uuid4()),
        itemId=dedupe_item,
        expectedChunks=1,
        totalSealedBytes=len(dedupe_bytes),
    )
    need(status == 200 and dedupe_opened.get("manifestId"), "dedupe open_upload failed", (status, dedupe_opened))
    dedupe_manifest = dedupe_opened["manifestId"]
    status, added = ctx.request(
        "storage", "add_chunks", ctx.endpoints.token,
        manifestId=dedupe_manifest,
        chunks=[{"chunkId": dedupe_chunk, "sealedBytes": len(dedupe_bytes)}],
    )
    need(status == 200 and added.get("inserted") == 1, "dedupe add_chunks failed", (status, added))
    status, signed = ctx.request(
        "storage", "sign_upload", ctx.endpoints.token,
        manifestId=dedupe_manifest,
        chunkId=dedupe_chunk,
    )
    need(status == 200 and signed.get("url"), "dedupe sign_upload failed", (status, {k: v for k, v in signed.items() if k != "url"}))
    put_status, _, _ = object_request("PUT", signed["url"], dedupe_bytes)
    need(200 <= put_status < 300, "dedupe signed object PUT failed", put_status)
    status, completed = ctx.request(
        "storage", "complete_chunk", ctx.endpoints.token,
        manifestId=dedupe_manifest,
        chunkId=dedupe_chunk,
    )
    need(status == 200 and completed.get("sealedBytes") == len(dedupe_bytes), "dedupe complete_chunk failed", (status, completed))
    status, committed = ctx.request(
        "storage", "commit_upload", ctx.endpoints.token,
        manifestId=dedupe_manifest,
    )
    need(status == 200 and committed.get("committed") is True, "dedupe commit_upload failed", (status, committed))
    ctx.erasure_extra_bytes += len(dedupe_bytes)
    ctx.erasure_extra_chunks += 1
    ctx.dedupe_chunk_id = dedupe_chunk
    ctx.dedupe_bytes = dedupe_bytes

    ctx.control.set_stored_bytes(ctx.user_id, allowance - 1)
    try:
        status, opened = ctx.request(
            "storage", "open_upload", ctx.endpoints.token,
            opId=str(uuid.uuid4()),
            itemId=quota_item,
            expectedChunks=1,
            totalSealedBytes=64,
        )
        need(status == 200 and opened.get("manifestId"), "boundary open_upload should remain admissible before reservation", (status, opened))
        refusal = expect_refusal(
            ctx.request(
                "storage", "add_chunks", ctx.endpoints.token,
                manifestId=opened["manifestId"],
                chunks=[{"chunkId": quota_chunk, "sealedBytes": 64}],
            ),
            409,
            "quota_exceeded",
            "declared bytes exceeded the remaining quota boundary",
        )

        # Dedupe positive path (protocol section 9): already-ledgered chunks
        # add no reservation, so dedupe remains available even at a full
        # allowance. Declaration of the ledgered chunk must not be
        # quota-refused, signing must report the object already present, and
        # the dedupe commit must succeed without new object bytes.
        status, reup_opened = ctx.request(
            "storage", "open_upload", ctx.endpoints.token,
            opId=str(uuid.uuid4()),
            itemId=str(uuid.uuid4()),
            expectedChunks=1,
            totalSealedBytes=len(dedupe_bytes),
        )
        need(status == 200 and reup_opened.get("manifestId"), "dedupe re-upload open failed at full allowance", (status, reup_opened))
        status, redeclared = ctx.request(
            "storage", "add_chunks", ctx.endpoints.token,
            manifestId=reup_opened["manifestId"],
            chunks=[{"chunkId": dedupe_chunk, "sealedBytes": len(dedupe_bytes)}],
        )
        need(
            status == 200,
            "already-ledgered chunk declaration was refused at a full allowance — dedupe must add no reservation",
            (status, redeclared),
        )
        status, resigned = ctx.request(
            "storage", "sign_upload", ctx.endpoints.token,
            manifestId=reup_opened["manifestId"],
            chunkId=dedupe_chunk,
        )
        need(
            status == 200 and resigned.get("alreadyPresent") is True,
            "dedupe re-upload did not report the ledgered object already present at a full allowance",
            (status, {k: v for k, v in resigned.items() if k != "url"}),
        )
        status, recommitted = ctx.request(
            "storage", "commit_upload", ctx.endpoints.token,
            manifestId=reup_opened["manifestId"],
        )
        need(
            status == 200 and recommitted.get("committed") is True,
            "dedupe commit was refused at a full allowance — no new object bytes should be ledgered",
            (status, recommitted),
        )
    finally:
        ctx.control.set_stored_bytes(ctx.user_id, len(ctx.sealed) + len(dedupe_bytes))
    return {"boundaryOpenAdmitted": True, "reservationRefusal": refusal, "dedupeAvailableAtFullAllowance": True}


def case_sweep(ctx):
    need(ctx.endpoints.sweep_secret, "missing sweep secret capability")
    wrong = expect_refusal(ctx.sweep("wrong-secret", {}), 401, "not_authorized", "wrong sweep secret was accepted")
    status, swept = ctx.sweep(ctx.endpoints.sweep_secret, {})
    need(status == 200 and swept.get("ok") is True, "authorized empty sweep failed", (status, swept))
    need(swept.get("expiredUploads") == 0, "empty fixture reported expired uploads", swept)
    return {"wrongSecretRefusal": wrong, "emptyPass": True}



def case_tombstone_retention_lifecycle(ctx):
    need(ctx.control, "missing lifecycle control hook")
    need(ctx.endpoints.sweep_secret, "missing sweep secret capability")

    item_id = str(uuid.uuid4())
    chunk_id = secrets.token_hex(32)
    sealed = bytes((index * 11) % 256 for index in range(64))
    status, opened = ctx.request(
        "storage", "open_upload", ctx.endpoints.token,
        opId=str(uuid.uuid4()),
        itemId=item_id,
        expectedChunks=1,
        totalSealedBytes=len(sealed),
    )
    need(status == 200 and opened.get("manifestId"), "retention upload open failed", (status, opened))
    manifest_id = opened["manifestId"]
    status, added = ctx.request(
        "storage", "add_chunks", ctx.endpoints.token,
        manifestId=manifest_id,
        chunks=[{"chunkId": chunk_id, "sealedBytes": len(sealed)}],
    )
    need(status == 200 and added.get("inserted") == 1, "retention chunk declaration failed", (status, added))
    status, signed = ctx.request(
        "storage", "sign_upload", ctx.endpoints.token,
        manifestId=manifest_id,
        chunkId=chunk_id,
    )
    need(status == 200 and signed.get("url"), "retention chunk signing failed", (status, {k: v for k, v in signed.items() if k != "url"}))
    put_status, _, _ = object_request("PUT", signed["url"], sealed)
    need(200 <= put_status < 300, "retention object PUT failed", put_status)
    status, completed = ctx.request(
        "storage", "complete_chunk", ctx.endpoints.token,
        manifestId=manifest_id,
        chunkId=chunk_id,
    )
    need(status == 200 and completed.get("completed") is True, "retention chunk completion failed", (status, completed))
    status, committed = ctx.request(
        "storage", "commit_upload", ctx.endpoints.token,
        manifestId=manifest_id,
    )
    need(status == 200 and committed.get("committed") is True, "retention upload commit failed", (status, committed))

    ciphertext = base64.b64encode(b"\x52" * 40).decode()
    upsert_body = dict(
        opId=str(uuid.uuid4()),
        targetKind="item",
        targetId=item_id,
        writeKind="upsert",
        baseRevision=None,
        ciphertext=ciphertext,
        manifestId=manifest_id,
    )
    status, upserted = ctx.request("sync", "write", ctx.endpoints.token, **upsert_body)
    need(status == 200 and upserted.get("outcome") == "applied", "retention item upsert failed", (status, upserted))
    delete_body = dict(
        opId=str(uuid.uuid4()),
        targetKind="item",
        targetId=item_id,
        writeKind="delete",
        baseRevision=upserted["serverRevision"],
        ciphertext=ciphertext,
    )
    status, deleted = ctx.request("sync", "write", ctx.endpoints.token, **delete_body)
    need(status == 200 and deleted.get("outcome") == "applied", "retention item delete failed", (status, deleted))

    status, fresh_sweep = ctx.sweep(ctx.endpoints.sweep_secret, {})
    need(status == 200 and fresh_sweep.get("retentionItems") == 0, "fresh tombstone entered retention early", (status, fresh_sweep))
    ctx.control.age_item_tombstone(ctx.user_id, item_id)
    status, prepared_sweep = ctx.sweep(ctx.endpoints.sweep_secret, {})
    need(
        status == 200
        and prepared_sweep.get("retentionItems") == 1
        and prepared_sweep.get("queuedChunks") == 1
        and prepared_sweep.get("deletedObjects") == 0,
        "aged tombstone retention was not prepared behind signed-PUT drainage",
        (status, prepared_sweep),
    )
    status, prepared_status = ctx.request(
        "storage", "cleanup_status", ctx.endpoints.token,
        itemIds=[item_id],
    )
    need(status == 200 and prepared_status.get("items") == [{"itemId": item_id, "itemRemaining": 1}], "retention cleanup status differed", (status, prepared_status))

    ctx.control.accelerate_object_deletions(ctx.user_id, chunk_id)
    status, deleting_sweep = ctx.sweep(ctx.endpoints.sweep_secret, {"prepare": False})
    need(
        status == 200 and deleting_sweep.get("deletedObjects") == 1,
        "lifecycle sweep did not delete exactly the retained tombstone object",
        (status, deleting_sweep),
    )
    status, after_status = ctx.request(
        "storage", "cleanup_status", ctx.endpoints.token,
        itemIds=[item_id],
    )
    need(status == 200 and after_status.get("items") == [{"itemId": item_id, "itemRemaining": 0}], "retention cleanup did not reach exact zero", (status, after_status))
    download_refusal = expect_refusal(
        ctx.request("storage", "sign_download", ctx.endpoints.token, chunkId=chunk_id),
        404,
        "chunk_not_found",
        "retained tombstone object remained downloadable",
    )
    status, feed = ctx.request(
        "sync", "feed", ctx.endpoints.token,
        cursor=deleted["serverRevision"] - 1,
        limit=1,
    )
    need_wellformed_feed_page(status, feed, deleted["serverRevision"] - 1, 1, "retention lifecycle feed page")
    rows = feed.get("rows", [])
    need(
        status == 200
        and len(rows) == 1
        and rows[0].get("targetId") == item_id
        and rows[0].get("tombstoned") is True,
        "retention object deletion purged sync tombstone metadata",
        (status, {"rows": len(rows), "first": rows[0] if rows else None}),
    )
    ctx.erasure_extra_chunks += 1
    ctx.erasure_extra_bytes += len(sealed)
    return {
        "freshRetentionItems": fresh_sweep.get("retentionItems"),
        "prepared": {
            "retentionItems": prepared_sweep.get("retentionItems"),
            "queuedChunks": prepared_sweep.get("queuedChunks"),
            "deletedObjects": prepared_sweep.get("deletedObjects"),
        },
        "deletedObjects": deleting_sweep.get("deletedObjects"),
        "itemRemainingAfter": 0,
        "downloadRefusal": download_refusal,
        "tombstoneRetained": True,
    }


def case_erasure(ctx):
    need(ctx.control, "missing control hook")

    # Incomplete-object evidence (protocol sections 13.1/15): erasure must
    # cover the union of ledgered and upload-expected ciphertext objects.
    # Land a full chunk object without committing its upload — present in
    # the store, expected by an open manifest, never ledgered — so the
    # finish assertions below prove erasure drained it too.
    incomplete_bytes = b"\x45" * 43
    incomplete_chunk = secrets.token_hex(32)
    status, incomplete_opened = ctx.request(
        "storage", "open_upload", ctx.endpoints.token,
        opId=str(uuid.uuid4()),
        itemId=str(uuid.uuid4()),
        expectedChunks=1,
        totalSealedBytes=len(incomplete_bytes),
    )
    need(status == 200 and incomplete_opened.get("manifestId"), "incomplete-fixture open_upload failed", (status, incomplete_opened))
    incomplete_manifest = incomplete_opened["manifestId"]
    status, added = ctx.request(
        "storage", "add_chunks", ctx.endpoints.token,
        manifestId=incomplete_manifest,
        chunks=[{"chunkId": incomplete_chunk, "sealedBytes": len(incomplete_bytes)}],
    )
    need(status == 200 and added.get("inserted") == 1, "incomplete-fixture add_chunks failed", (status, added))
    status, signed = ctx.request(
        "storage", "sign_upload", ctx.endpoints.token,
        manifestId=incomplete_manifest,
        chunkId=incomplete_chunk,
    )
    need(status == 200 and signed.get("url"), "incomplete-fixture sign_upload failed", (status, {k: v for k, v in signed.items() if k != "url"}))
    put_status, _, _ = object_request("PUT", signed["url"], incomplete_bytes)
    need(200 <= put_status < 300, "incomplete-fixture object PUT failed", put_status)
    status, completed = ctx.request(
        "storage", "complete_chunk", ctx.endpoints.token,
        manifestId=incomplete_manifest,
        chunkId=incomplete_chunk,
    )
    need(status == 200 and completed.get("sealedBytes") == len(incomplete_bytes), "incomplete-fixture complete_chunk failed", (status, completed))
    need(
        ctx.control.chunk_object_exists(ctx.user_id, incomplete_chunk),
        "incomplete-fixture object missing before erasure",
        incomplete_chunk,
    )
    # complete_chunk ledgers the chunk atomically (protocol section 14 item
    # 5) even though its upload never commits, so it joins the erasure
    # ciphertext accounting exactly like a committed chunk.
    ctx.erasure_extra_chunks += 1
    ctx.erasure_extra_bytes += len(incomplete_bytes)

    operation_id = str(uuid.uuid4())
    status, erasing = ctx.request(
        "storage", "erase_account", ctx.endpoints.token,
        operationId=operation_id,
    )
    need(status == 202 and erasing.get("stage") == "objects_pending", "erasure did not respect signed-url drainage", (status, erasing))
    need(
        erasing.get("chunkCount") == 1 + ctx.erasure_extra_chunks
        and erasing.get("sealedBytes") == len(ctx.sealed) + ctx.erasure_extra_bytes,
        "erasure ciphertext accounting differed",
        erasing,
    )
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
    "device.rename-revoke-exact-retry": case_device_rename_revoke,
    "pairing.bootstrap-claim-exact-retry": case_pairing_bootstrap_claim,
    "pairing.rotation-exact-retry": case_pairing_rotation_revocation,
    "sync.write-shape-rules-refused": case_write_shape_rules,
    "transport.invalid-write-base64-refused": case_invalid_base64,
    "upload.open-exact-retry-conflict": case_open_upload,
    "upload.chunk-object-roundtrip": case_object_roundtrip,
    "sync.write-exact-retry-feed": case_sync_write_feed,
    "sync.rate-limited-exact-retry": case_rate_limited_exact_retry,
    "sync.recovery-key-exact-retry": case_recovery_key_exact_retry,
    "sync.compare-write-conflict-and-advance": case_compare_write_conflict_and_advance,
    "sync.concurrent-compare-writes": case_concurrent_compare_writes,
    "storage.recompaction-generations": case_recompaction_generations,
    "sync.response-loss-exact-retry": case_response_loss_exact_retry,
    "sync.mixed-feed-paging": case_mixed_feed_paging,
    "sync.feed-byte-budget": case_feed_byte_budget,
    "storage.tombstone-retention-lifecycle": case_tombstone_retention_lifecycle,
    "sync.delete-tombstone-exact-retry": case_delete_tombstone_exact_retry,
    "storage.tombstone-object-cleanup": case_tombstone_object_cleanup,
    "sync.export-metadata": case_export,
    "sync.export-paging": case_export_paging,
    "storage.cleanup-status-array": case_cleanup_status,
    "storage.quota-reservation-refusal": case_quota_reservation_refusal,
    "sweep.authorization-and-empty-pass": case_sweep,
    "erasure.drainage-and-exact-retry": case_erasure,
}


class PortableControl:
    def __init__(self, admin_uri):
        self.admin_uri = admin_uri

    def cut_chunk_object_once(self, user_id, chunk_id):
        ObjectStore.cut_once.add(f"/library-live/owner/{user_id}/chunks/{chunk_id}")

    def chunk_object_exists(self, user_id, chunk_id):
        return f"/library-live/owner/{user_id}/chunks/{chunk_id}" in ObjectStore.objects

    def write_chunk_object(self, user_id, chunk_id, payload):
        ObjectStore.objects[f"/library-live/owner/{user_id}/chunks/{chunk_id}"] = payload

    def age_item_tombstone(self, user_id, item_id):
        psql(self.admin_uri, (
            "update public.shelf_items set tombstoned_at = now() - interval '31 days' "
            f"where user_id = '{user_id}' and item_id = '{item_id}';"
        ))

    def accelerate_object_deletions(self, user_id, chunk_id):
        psql(self.admin_uri, (
            "update public.shelf_object_deletions set not_before = now() - interval '1 minute' "
            f"where user_id = '{user_id}' and chunk_id = '{chunk_id}';"
        ))

    def accelerate_deletions(self, user_id):
        psql(self.admin_uri, (
            "update public.shelf_object_deletions set not_before = now() - interval '1 minute' "
            f"where user_id = '{user_id}';"
            "update public.shelf_chunk_rewrites set last_signed_at = now() - interval '17 minutes' "
            f"where user_id = '{user_id}';"
        ))

    def provision_pairing(self, user_id, pairing_hash, expired=False):
        expiry = "now() - interval '1 second'" if expired else "null"
        psql(
            self.admin_uri,
            f"select public.library_portable_provision_pairing('{user_id}', '{pairing_hash}', {expiry});",
        )

    def owner_object_exists(self, user_id):
        prefix = f"/library-live/owner/{user_id}/chunks/"
        return any(key.startswith(prefix) for key in ObjectStore.objects)

    def auth_identity_count(self, user_id):
        return int(psql_scalar(self.admin_uri, f"select count(*) from auth.users where id = '{user_id}'"))

    def member_token_count(self, user_id):
        return int(psql_scalar(
            self.admin_uri,
            f"select count(*) from public.library_portable_credentials where user_id = '{user_id}'",
        ))

    def exhaust_rate(self, user_id, action, count):
        psql(self.admin_uri, (
            "insert into public.shelf_rate_windows(user_id, action, window_started_at, request_count) "
            f"values ('{user_id}', '{action}', now(), {int(count)}) "
            f"on conflict (user_id, action) do update set window_started_at = now(), request_count = {int(count)};"
        ))

    def clear_rate(self, user_id, action):
        psql(self.admin_uri, f"delete from public.shelf_rate_windows where user_id = '{user_id}' and action = '{action}';")

    def set_stored_bytes(self, user_id, stored_bytes):
        psql(self.admin_uri, f"update public.shelf_usage set stored_bytes = {int(stored_bytes)} where user_id = '{user_id}';")


@contextmanager
def portable_local_fixture():
    suffix = f"{os.getpid()}-{int(time.time())}"
    pg = f"library-conformance-pg-{suffix}"
    server = None
    objects = None
    use_docker = docker_available()
    pgdata_dir = None
    try:
        env = os.environ.copy()
        env["PGPASSWORD"] = "test"
        if use_docker:
            subprocess.run(["docker", "rm", "-f", pg], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            subprocess.run([
                "docker", "run", "--rm", "-d", "--name", pg,
                "-e", "POSTGRES_PASSWORD=test", "-p", "127.0.0.1::5432", "postgres:18",
            ], check=True, stdout=subprocess.DEVNULL)
            port_line = subprocess.check_output(["docker", "port", pg, "5432/tcp"], text=True).strip().splitlines()[0]
            pg_port = int(port_line.rsplit(":", 1)[1])
            subprocess.run(
                [shutil.which("bash") or "bash", (ROOT / "tool/wait_postgres.sh").as_posix(), "127.0.0.1", str(pg_port), "postgres", "postgres"],
                check=True,
                env=env,
            )
        else:
            # Host-only scratch cluster, same arrangement as the reference
            # fixture: initdb trust auth on loopback, no Docker dependency.
            pgdata_dir = Path(tempfile.mkdtemp(prefix="library-conformance-portable-pgdata-"))
            pg_port = free_port()
            initdb = host_fixture.pg_bin("initdb")
            pg_ctl = host_fixture.pg_bin("pg_ctl")
            subprocess.run(
                [initdb, "-D", str(pgdata_dir), "-U", "postgres", "--auth=trust",
                 "--no-instructions", "--encoding=UTF8"],
                check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            )
            subprocess.run(
                [pg_ctl, "-D", str(pgdata_dir), "-l", str(pgdata_dir / "postgres.log"),
                 "-w", "-o", f"-p {pg_port} -c listen_addresses=127.0.0.1", "start"],
                check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            )
            psql_bin = host_fixture.pg_bin("psql")
            for _ in range(60):
                probe = subprocess.run(
                    [psql_bin, "-X", "-h", "127.0.0.1", "-p", str(pg_port),
                     "-U", "postgres", "-d", "postgres", "-c", "select 1"],
                    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                )
                if probe.returncode == 0:
                    break
                time.sleep(0.5)
            else:
                raise RuntimeError("host scratch PostgreSQL did not become ready")
        admin_uri = f"postgres://postgres:test@127.0.0.1:{pg_port}/postgres"
        # Invoked through bash explicitly: POSIX exec uses the shebang, but
        # Windows has no shebang resolution, and git-bash is already a hard
        # dependency of this repository's tooling. shutil.which is required
        # rather than a bare "bash": CreateProcess searches System32 before
        # PATH on Windows, which would silently resolve to WSL bash (no /c
        # mounts, no MSYS path conversion) even when git-bash is installed.
        subprocess.run(
            [shutil.which("bash") or "bash", (ROOT / "backends/library/portable/migrate.sh").as_posix(), admin_uri],
            check=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
        )

        user_id = str(uuid.uuid4())
        service_password = secrets.token_urlsafe(18)
        pairing_material = {}
        psql(admin_uri, f"alter role service_role login password '{service_password}';")
        provision_env = os.environ.copy()
        provision_env["LIBRARY_PG_ADMIN_URL"] = admin_uri
        provisioned = subprocess.run(
            [
                sys.executable,
                str(ROOT / "backends/library/portable/provision_pairing.py"),
                "--member-id", user_id,
            ],
            env=provision_env,
            check=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        provision_lines = provisioned.stdout.splitlines()
        main_pairing_text = provision_lines[1] if len(provision_lines) > 1 else ""
        need(main_pairing_text.startswith("DLP1-"), "bootstrap provisioning tool did not return a pairing secret", provisioned.stdout)
        pairing_material["main"] = (None, main_pairing_text)
        for name in ("unregistered", "expired", "revoked"):
            pairing_raw, pairing_text = pairing_secret()
            pairing_material[name] = (pairing_raw, pairing_text)
            pairing_hash = hashlib.sha256(pairing_raw).hexdigest()
            psql(admin_uri, f"select public.library_portable_provision_pairing('{user_id}', '{pairing_hash}', null);")
        psql(admin_uri, "alter database postgres set DateStyle = 'SQL, DMY';")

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

        pairing_url = f"http://127.0.0.1:{portable_port}/pairing"
        credentials = {}
        credential_device_ids = {}
        for name in ("main", "unregistered", "expired", "revoked"):
            credential_raw, credential_text = device_credential_secret()
            device_id = str(uuid.uuid4())
            claim_body = {
                "action": "claim_pairing",
                "pairingSecret": pairing_material[name][1],
                "deviceId": device_id,
                "credentialHash": hashlib.sha256(credential_raw).hexdigest(),
                "claimId": str(uuid.uuid4()),
            }
            status, claim = post_json(pairing_url, claim_body)
            need(status == 200 and claim.get("claimed") is True and valid_uuid_text(claim.get("memberId")), "bootstrap pairing claim failed", (name, status, claim))
            credentials[name] = credential_text
            credential_device_ids[name] = device_id
        psql(
            admin_uri,
            "update public.library_portable_credentials set expires_at = now() - interval '1 second' "
            f"where user_id = '{user_id}' and device_id = '{credential_device_ids['expired']}';"
            "update public.library_portable_credentials set revoked_at = now() "
            f"where user_id = '{user_id}' and device_id = '{credential_device_ids['revoked']}';",
        )
        endpoints = Endpoints(
            sync_url=f"http://127.0.0.1:{portable_port}/sync",
            storage_url=f"http://127.0.0.1:{portable_port}/storage",
            sweep_url=f"http://127.0.0.1:{portable_port}/sweep",
            token=credentials["main"],
            expired_token=credentials["expired"],
            revoked_token=credentials["revoked"],
            sweep_secret="portable-conformance-sweep-secret",
            pairing_url=pairing_url,
            device_id=credential_device_ids["main"],
            unregistered_token=credentials["unregistered"],
            unregistered_device_id=credential_device_ids["unregistered"],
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
        if use_docker:
            subprocess.run(["docker", "rm", "-f", pg], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if pgdata_dir is not None:
            try:
                subprocess.run(
                    [host_fixture.pg_bin("pg_ctl"), "-D", str(pgdata_dir), "-m", "immediate", "stop"],
                    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                )
            except Exception:
                pass
            shutil.rmtree(pgdata_dir, ignore_errors=True)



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

    def cut_chunk_object_once(self, user_id, chunk_id):
        ObjectStore.cut_once.add(f"/library-live/owner/{user_id}/chunks/{chunk_id}")

    def chunk_object_exists(self, user_id, chunk_id):
        return f"/library-live/owner/{user_id}/chunks/{chunk_id}" in ObjectStore.objects

    def write_chunk_object(self, user_id, chunk_id, payload):
        ObjectStore.objects[f"/library-live/owner/{user_id}/chunks/{chunk_id}"] = payload

    def age_item_tombstone(self, user_id, item_id):
        self.execute(
            "update public.shelf_items set tombstoned_at = now() - interval '31 days' "
            f"where user_id = '{user_id}' and item_id = '{item_id}';"
        )

    def accelerate_object_deletions(self, user_id, chunk_id):
        self.execute(
            "update public.shelf_object_deletions set not_before = now() - interval '1 minute' "
            f"where user_id = '{user_id}' and chunk_id = '{chunk_id}';"
        )

    def accelerate_deletions(self, user_id):
        self.execute(
            "update public.shelf_object_deletions set not_before = now() - interval '1 minute' "
            f"where user_id = '{user_id}';"
            "update public.shelf_chunk_rewrites set last_signed_at = now() - interval '17 minutes' "
            f"where user_id = '{user_id}';"
        )

    def owner_object_exists(self, user_id):
        prefix = f"/library-live/owner/{user_id}/chunks/"
        return any(key.startswith(prefix) for key in ObjectStore.objects)

    def auth_identity_count(self, user_id):
        return int(self.scalar(f"select count(*) from auth.users where id = '{user_id}'"))

    def exhaust_rate(self, user_id, action, count):
        self.execute(
            "insert into public.shelf_rate_windows(user_id, action, window_started_at, request_count) "
            f"values ('{user_id}', '{action}', now(), {int(count)}) "
            f"on conflict (user_id, action) do update set window_started_at = now(), request_count = {int(count)};"
        )

    def clear_rate(self, user_id, action):
        self.execute(f"delete from public.shelf_rate_windows where user_id = '{user_id}' and action = '{action}';")

    def set_stored_bytes(self, user_id, stored_bytes):
        self.execute(f"update public.shelf_usage set stored_bytes = {int(stored_bytes)} where user_id = '{user_id}';")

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
    use_docker = False
    pgdata_dir = None
    rest_process = None
    rest_log_handle = None
    try:
        use_docker = docker_available()
        env = os.environ.copy()
        env["PGPASSWORD"] = "test"
        if use_docker:
            subprocess.run(["docker", "rm", "-f", pg], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            subprocess.run(["docker", "rm", "-f", rest], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            subprocess.run([
                "docker", "run", "--rm", "-d", "--name", pg,
                "-e", "POSTGRES_PASSWORD=test", "-p", "127.0.0.1::5432", "postgres:18",
            ], check=True, stdout=subprocess.DEVNULL)
            port_line = subprocess.check_output(["docker", "port", pg, "5432/tcp"], text=True).strip().splitlines()[0]
            pg_port = int(port_line.rsplit(":", 1)[1])
            subprocess.run(
                [shutil.which("bash") or "bash", (ROOT / "tool/wait_postgres.sh").as_posix(), "127.0.0.1", str(pg_port), "postgres", "postgres"],
                check=True,
                env=env,
            )
        else:
            # Host-only scratch cluster: initdb trust auth on loopback. psql is
            # already a hard requirement of this fixture (ReferenceControl and
            # the shape proxy shell out to it), so this path adds no new host
            # dependency — it removes the Docker one.
            pgdata_dir = Path(tempfile.mkdtemp(prefix="library-conformance-ref-pgdata-"))
            pg_port = free_port()
            initdb = host_fixture.pg_bin("initdb")
            pg_ctl = host_fixture.pg_bin("pg_ctl")
            subprocess.run(
                [initdb, "-D", str(pgdata_dir), "-U", "postgres", "--auth=trust",
                 "--no-instructions", "--encoding=UTF8"],
                check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            )
            subprocess.run(
                [pg_ctl, "-D", str(pgdata_dir), "-l", str(pgdata_dir / "postgres.log"),
                 "-w", "-o", f"-p {pg_port} -c listen_addresses=127.0.0.1", "start"],
                check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            )
            psql_bin = host_fixture.pg_bin("psql")
            for _ in range(60):
                probe = subprocess.run(
                    [psql_bin, "-X", "-h", "127.0.0.1", "-p", str(pg_port),
                     "-U", "postgres", "-d", "postgres", "-c", "select 1"],
                    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                )
                if probe.returncode == 0:
                    break
                time.sleep(0.5)
            else:
                raise RuntimeError("host scratch PostgreSQL did not become ready")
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
        if use_docker:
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
        else:
            # Pinned native PostgREST v14.1 — the same version as the Docker
            # reference image, sha256-pinned by the host fixture toolchain.
            rest_exe = host_fixture.ensure_postgrest()
            rest_env = os.environ.copy()
            rest_env.update({
                "PGRST_DB_URI": rest_uri,
                "PGRST_DB_SCHEMAS": "public",
                "PGRST_DB_ANON_ROLE": "anon",
                "PGRST_JWT_SECRET": live_fixture.JWT_SECRET,
                "PGRST_SERVER_PORT": str(rest_port),
                "PGRST_SERVER_HOST": "127.0.0.1",
            })
            rest_log_handle = open(pgdata_dir / "postgrest.log", "w", encoding="utf-8")
            rest_process = subprocess.Popen(
                [rest_exe], env=rest_env,
                stdout=rest_log_handle, stderr=subprocess.STDOUT, text=True,
            )
        for _ in range(60):
            try:
                urllib.request.urlopen(f"http://127.0.0.1:{rest_port}/", timeout=1).close()
                break
            except urllib.error.HTTPError:
                break
            except Exception:
                time.sleep(0.25)
        else:
            if use_docker:
                logs = subprocess.run(["docker", "logs", rest], text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT).stdout
            else:
                logs = f"native postgrest; see {pgdata_dir / 'postgrest.log'}"
            raise RuntimeError(f"PostgREST did not become ready: {logs}")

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
        if use_docker:
            subprocess.run(["docker", "rm", "-f", rest], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            subprocess.run(["docker", "rm", "-f", pg], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if rest_process is not None and rest_process.poll() is None:
            rest_process.terminate()
            try:
                rest_process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                rest_process.kill()
        if rest_log_handle is not None:
            try:
                rest_log_handle.close()
            except Exception:
                pass
        if pgdata_dir is not None:
            try:
                subprocess.run(
                    [host_fixture.pg_bin("pg_ctl"), "-D", str(pgdata_dir), "-m", "immediate", "stop"],
                    stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                )
            except Exception:
                pass
            shutil.rmtree(pgdata_dir, ignore_errors=True)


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
    if endpoints.pairing_url:
        capabilities.add("pairing:dlp1")
    if control and hasattr(control, "provision_pairing"):
        capabilities.add("control:pairing")
    if control:
        capabilities.update({"control:lifecycle", "control:object-evidence", "control:auth-evidence", "control:quota", "control:rate"})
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
        device_id=endpoints.device_id or str(uuid.uuid4()),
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
