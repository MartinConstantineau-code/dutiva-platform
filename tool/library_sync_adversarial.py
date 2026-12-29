#!/usr/bin/env python3
"""Library sync adversarial doubles harness.

Design: docs/architecture/backend/library-sync-conformance.md section 5. The conformance
corpus proves what correct endpoints do; this harness proves the corpus and
the client-visible invariants DETECT incorrect behavior, and that the
protocol's exact-retry semantics recover from transport loss.

Two kinds of adversarial evidence live here:

- recovery probes: inject one transport fault around a committed mutation,
  then prove exact retry recovers byte-identically (lossy transport double);
- nonconformance detection runs: execute the existing conformance corpus
  against a deliberately rigged arrangement (misordering endpoint, object
  tampering) and verify the corpus goes red where the matrix says it must.
  A corpus that stays green against a broken endpoint is vacuous; this
  harness is the meta-test that prevents that.

Honesty rule from the design: where DLS1 cannot cryptographically detect a
violation class (rollback/forking), the report states the limit explicitly
rather than converting it into a pass.
"""

import argparse
import base64
import hashlib
import http.client
import json
import secrets
import socket
import threading
import time
import urllib.error
import urllib.request
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import library_sync_conformance as conformance
from library_sync_conformance import (
    CaseFailure,
    need,
    portable_local_fixture,
    post_json,
)

ROOT = conformance.ROOT
MATRIX_PATH = ROOT / "docs/specs/library-sync-adversarial-matrix.json"

JSON_OPENER = conformance.JSON_OPENER


# ---------------------------------------------------------------------------
# Lossy transport fault injection (design 5.1)
#
# The existing per-operation drop proxy in the conformance runner proves one
# fault type (drop after committed forward). These helpers generalize the
# pattern to the remaining design-required fault types: truncated bodies,
# delay beyond client timeout, and duplicated requests.
# ---------------------------------------------------------------------------


def _forward_once(target_url, payload, forward_headers, timeout=15):
    req = urllib.request.Request(target_url, data=payload, method="POST", headers=forward_headers)
    try:
        with JSON_OPENER.open(req, timeout=timeout) as res:
            return res.status, res.read()
    except urllib.error.HTTPError as err:
        return err.code, err.read()


class OneShotFaultProxy:
    """Forward exactly one JSON POST to target_url, apply a fault to the
    client-visible response, and record what the upstream actually did.

    fault modes:
      truncate — write only part of the upstream body while declaring the
        full content-length, then close; the client sees a truncated body
      delay    — hold the upstream response until after the client times out
    """

    def __init__(self, target_url, fault, hold_seconds=4.0):
        self.target_url = target_url
        self.fault = fault
        self.hold_seconds = hold_seconds
        self.forwarded = threading.Event()
        self.upstream = {}
        proxy_self = self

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
                status, body = _forward_once(proxy_self.target_url, payload, forward_headers)
                proxy_self.upstream["status"] = status
                proxy_self.upstream["body"] = body
                proxy_self.forwarded.set()
                if proxy_self.fault == "truncate":
                    half = body[: max(1, len(body) // 2)]
                    self.send_response(status)
                    self.send_header("content-type", "application/json")
                    self.send_header("content-length", str(len(body)))
                    self.end_headers()
                    self.wfile.write(half)
                elif proxy_self.fault == "delay":
                    time.sleep(proxy_self.hold_seconds)
                    try:
                        self.send_response(status)
                        self.send_header("content-type", "application/json")
                        self.send_header("content-length", str(len(body)))
                        self.end_headers()
                        self.wfile.write(body)
                    except (BrokenPipeError, ConnectionResetError, socket.error):
                        pass
                self.close_connection = True

        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.server.daemon_threads = True
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()
        self.url = f"http://127.0.0.1:{self.server.server_address[1]}/"

    def close(self):
        self.server.shutdown()
        self.server.server_close()
        self.thread.join(timeout=5)


def post_json_through_fault(target_url, body, headers, fault, client_timeout=2.0, hold_seconds=4.0):
    """POST body through a one-shot fault proxy. Returns (upstream_status,
    upstream_json_body). The client-visible side is expected to fail; this
    helper asserts that it does and that the upstream mutation committed."""
    proxy = OneShotFaultProxy(target_url, fault, hold_seconds=hold_seconds)
    try:
        client_failed = False
        try:
            result = post_json(proxy.url, body, headers=headers, timeout=client_timeout)
            raise CaseFailure(f"{fault} proxy unexpectedly returned a clean response: {result}")
        except CaseFailure:
            raise
        except (urllib.error.URLError, TimeoutError, ConnectionError, http.client.HTTPException):
            client_failed = True
        need(client_failed, f"{fault} proxy client side did not fail")
        need(proxy.forwarded.wait(5), f"{fault} proxy did not forward the mutation")
        need(
            200 <= proxy.upstream.get("status", 0) < 300,
            f"{fault} proxy upstream mutation failed",
            proxy.upstream.get("status"),
        )
        return proxy.upstream["status"], json.loads(proxy.upstream["body"])
    finally:
        proxy.close()


# ---------------------------------------------------------------------------
# Recovery probes (lossy transport double)
# ---------------------------------------------------------------------------


def fresh_write_body():
    return dict(
        opId=str(uuid.uuid4()),
        targetKind="collection",
        targetId=str(uuid.uuid4()),
        writeKind="upsert",
        baseRevision=None,
        ciphertext=base64.b64encode(secrets.token_bytes(40)).decode(),
    )


def probe_truncation_recovery(endpoints, device_id):
    """Truncated response bodies: the client cannot parse the receipt, so the
    mutation's outcome is uncertain; exact retry must recover byte-identically."""
    write_body = fresh_write_body()
    forwarded = dict(write_body, action="write", deviceId=device_id)
    upstream_status, upstream_body = post_json_through_fault(
        endpoints.sync_url,
        forwarded,
        {"authorization": f"Bearer {endpoints.token}"},
        fault="truncate",
    )
    need(
        upstream_status == 200 and upstream_body.get("outcome") == "applied",
        "truncated-response write did not commit upstream",
        (upstream_status, upstream_body),
    )
    status, retry = post_json(
        endpoints.sync_url,
        forwarded,
        {"authorization": f"Bearer {endpoints.token}"},
    )
    need(
        status == 200 and retry == upstream_body,
        "truncation exact retry differed from committed receipt",
        (upstream_body, retry),
    )
    return {"truncatedUpstreamStatus": upstream_status, "exactRetryAfterTruncation": True}


def probe_delay_recovery(endpoints, device_id):
    """Responses delayed beyond the client timeout: the client gave up while
    the server committed; exact retry must recover byte-identically."""
    write_body = fresh_write_body()
    forwarded = dict(write_body, action="write", deviceId=device_id)
    upstream_status, upstream_body = post_json_through_fault(
        endpoints.sync_url,
        forwarded,
        {"authorization": f"Bearer {endpoints.token}"},
        fault="delay",
        client_timeout=1.0,
        hold_seconds=3.0,
    )
    need(
        upstream_status == 200 and upstream_body.get("outcome") == "applied",
        "delayed-response write did not commit upstream",
        (upstream_status, upstream_body),
    )
    status, retry = post_json(
        endpoints.sync_url,
        forwarded,
        {"authorization": f"Bearer {endpoints.token}"},
    )
    need(
        status == 200 and retry == upstream_body,
        "delay exact retry differed from committed receipt",
        (upstream_body, retry),
    )
    return {"delayedUpstreamStatus": upstream_status, "exactRetryAfterDelay": True}


def probe_duplicate_dedupe(endpoints, device_id):
    """Duplicated requests: the same mutation bytes arriving concurrently —
    the transport-level shape of a retry racing the original — must apply
    exactly once and return identical receipts."""
    write_body = fresh_write_body()
    forwarded = dict(write_body, action="write", deviceId=device_id)
    outcomes = [None, None]

    def fire(index):
        outcomes[index] = post_json(
            endpoints.sync_url,
            forwarded,
            {"authorization": f"Bearer {endpoints.token}"},
        )

    threads = [threading.Thread(target=fire, args=(i,)) for i in range(2)]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join(timeout=15)
    first, second = outcomes
    need(first is not None and second is not None, "duplicate write thread missing outcome")
    first_status, first_body = first
    second_status, second_body = second
    need(
        first_status == 200 and second_status == 200,
        "duplicate concurrent writes did not both succeed",
        (first, second),
    )
    need(
        first_body == second_body,
        "duplicate concurrent writes returned differing receipts",
        (first_body, second_body),
    )
    need(
        first_body.get("outcome") == "applied" and isinstance(first_body.get("serverRevision"), int),
        "duplicate concurrent writes did not apply",
        first_body,
    )
    status, feed = post_json(
        endpoints.sync_url,
        {"action": "feed", "deviceId": device_id, "cursor": 0, "limit": 50},
        {"authorization": f"Bearer {endpoints.token}"},
    )
    rows = feed.get("rows") if isinstance(feed, dict) else []
    matching = [row for row in rows if row.get("targetId") == write_body["targetId"]]
    need(
        len(matching) == 1,
        "duplicate concurrent writes produced more than one feed row",
        matching,
    )
    return {
        "identicalReceipts": True,
        "singleFeedRow": True,
        "serverRevision": first_body["serverRevision"],
    }


def probe_endpoint_unavailability(endpoints, device_id):
    """Endpoint unavailability (protocol section 15): a mutation attempted
    against an unreachable endpoint surfaces as a transport failure — never
    as a success, a protocol refusal or a hang — and commits nothing, so the
    same operation bytes apply cleanly once the endpoint is reachable again."""
    write_body = fresh_write_body()
    forwarded = dict(write_body, action="write", deviceId=device_id)
    sock = socket.socket()
    sock.bind(("127.0.0.1", 0))
    dead_port = sock.getsockname()[1]
    sock.close()
    refused = False
    try:
        post_json(
            f"http://127.0.0.1:{dead_port}/",
            forwarded,
            {"authorization": f"Bearer {endpoints.token}"},
            timeout=3,
        )
    except (urllib.error.URLError, ConnectionError, TimeoutError, OSError):
        refused = True
    need(refused, "unreachable endpoint write did not surface as a transport failure")
    status, applied = post_json(
        endpoints.sync_url,
        forwarded,
        {"authorization": f"Bearer {endpoints.token}"},
    )
    need(
        status == 200 and applied.get("outcome") == "applied",
        "write after unavailability did not apply cleanly — the unreachable attempt must have committed nothing",
        (status, applied),
    )
    status, retry = post_json(
        endpoints.sync_url,
        forwarded,
        {"authorization": f"Bearer {endpoints.token}"},
    )
    need(
        status == 200 and retry == applied,
        "exact retry after unavailability differed from committed receipt",
        (applied, retry),
    )
    return {"unreachableSurfacedAsTransportFailure": True, "exactRetryAfterReavailability": True}


RECOVERY_PROBES = {
    "lossy.truncated-body-exact-retry": probe_truncation_recovery,
    "lossy.delay-beyond-timeout-exact-retry": probe_delay_recovery,
    "lossy.duplicate-request-dedupe": probe_duplicate_dedupe,
    "lossy.endpoint-unavailable-transport-failure": probe_endpoint_unavailability,
}


# ---------------------------------------------------------------------------
# Object-tampering double (design 5.4)
#
# The fixture object store is in-process, so tampering is direct and exact.
# The evidentiary split the probes establish:
#   - wrong LENGTH is endpoint-detectable: complete_chunk verifies the landed
#     object against the declared sealed bytes and must refuse;
#   - wrong BYTES at the same length are endpoint-invisible by design — chunk
#     content is opaque ciphertext to the endpoint — and detection is exactly
#     the client-visible invariant: byte comparison after a signed download.
# ---------------------------------------------------------------------------

object_request = conformance.object_request


def post_storage(endpoints, action, device_id, **fields):
    body = dict(fields)
    body["action"] = action
    body.setdefault("deviceId", device_id)
    return post_json(
        endpoints.storage_url,
        body,
        {"authorization": f"Bearer {endpoints.token}"},
    )


def open_single_chunk_upload(endpoints, device_id, item_id, sealed):
    """Open a one-chunk upload manifest and declare its chunk. Returns
    (manifest_id, chunk_id)."""
    manifest_id = str(uuid.uuid4())
    chunk_id = secrets.token_hex(32)
    status, opened = post_storage(
        endpoints, "open_upload", device_id,
        opId=str(uuid.uuid4()),
        itemId=item_id,
        expectedChunks=1,
        totalSealedBytes=len(sealed),
        manifestId=manifest_id,
    )
    need(status == 200 and opened.get("ok") is True and opened.get("manifestId"), "probe open_upload failed", (status, opened))
    manifest_id = opened["manifestId"]
    status, added = post_storage(
        endpoints, "add_chunks", device_id,
        manifestId=manifest_id,
        chunks=[{"chunkId": chunk_id, "sealedBytes": len(sealed)}],
    )
    need(status == 200 and added.get("inserted") == 1, "probe add_chunks failed", (status, added))
    return manifest_id, chunk_id


def probe_wrong_length_detection(endpoints, device_id, control, user_id):
    """A truncated/extended object landing in the store is detected at
    completion: the endpoint compares landed bytes against the declaration."""
    sealed = secrets.token_bytes(96)
    item_id = str(uuid.uuid4())
    manifest_id, chunk_id = open_single_chunk_upload(endpoints, device_id, item_id, sealed)
    control.write_chunk_object(user_id, chunk_id, sealed[:40])
    status, completion = post_storage(
        endpoints, "complete_chunk", device_id,
        manifestId=manifest_id,
        chunkId=chunk_id,
    )
    need(
        status == 409 and completion.get("error") == "upload_incomplete",
        "wrong-length object was accepted as complete — endpoint byte verification absent",
        (status, completion),
    )
    return {"refusedWith": completion.get("error"), "status": status}


def probe_wrong_bytes_same_length(endpoints, device_id, control, user_id):
    """Substituted bytes at the declared length: record what the endpoint can
    and cannot see. Chunk content is opaque ciphertext to the endpoint, so
    acceptance is the expected honest outcome — integrity over ciphertext is
    the client-side encryption MAC, not endpoint evidence. Whichever way the
    endpoint behaves, the probe records it truthfully."""
    sealed = secrets.token_bytes(96)
    item_id = str(uuid.uuid4())
    manifest_id, chunk_id = open_single_chunk_upload(endpoints, device_id, item_id, sealed)
    substituted = bytes(byte ^ 0xFF for byte in sealed)
    control.write_chunk_object(user_id, chunk_id, substituted)
    status, completion = post_storage(
        endpoints, "complete_chunk", device_id,
        manifestId=manifest_id,
        chunkId=chunk_id,
    )
    accepted = status == 200
    return {
        "endpointAcceptedSubstitution": accepted,
        "status": status,
        "error": completion.get("error"),
        "interpretation": (
            "endpoint treats chunk bytes as opaque ciphertext; same-length substitution is "
            "invisible endpoint-side and detection is the client-side encryption MAC"
            if accepted else
            "endpoint verifies landed content beyond length — stronger than required"
        ),
    }


def probe_download_substitution_detection(endpoints, device_id, control, user_id):
    """The client-visible invariant: after an honest commit, substitute the
    store bytes and prove the signed-download byte comparison observes the
    substitution. This is the detection surface a real client exercises."""
    sealed = secrets.token_bytes(96)
    item_id = str(uuid.uuid4())
    manifest_id, chunk_id = open_single_chunk_upload(endpoints, device_id, item_id, sealed)
    status, signed = post_storage(
        endpoints, "sign_upload", device_id,
        manifestId=manifest_id,
        chunkId=chunk_id,
    )
    need(status == 200 and signed.get("url"), "probe sign_upload failed", (status, signed))
    put_status, _, _ = object_request("PUT", signed["url"], sealed)
    need(200 <= put_status < 300, "probe object PUT failed", put_status)
    status, completed = post_storage(
        endpoints, "complete_chunk", device_id,
        manifestId=manifest_id,
        chunkId=chunk_id,
    )
    need(status == 200, "probe complete_chunk failed", (status, completed))
    status, committed = post_storage(
        endpoints, "commit_upload", device_id,
        manifestId=manifest_id,
    )
    need(status == 200 and committed.get("committed") is True, "probe commit_upload failed", (status, committed))
    substituted = bytes(byte ^ 0xFF for byte in sealed)
    control.write_chunk_object(user_id, chunk_id, substituted)
    status, download = post_storage(
        endpoints, "sign_download", device_id,
        chunkId=chunk_id,
    )
    need(status == 200 and download.get("url"), "probe sign_download failed", (status, download))
    get_status, got, _ = object_request("GET", download["url"])
    need(get_status == 200, "probe object GET failed", get_status)
    need(len(got) == len(sealed), "substituted object length changed unexpectedly", (len(got), len(sealed)))
    need(
        got != sealed,
        "byte comparison did not observe the substitution — probe invalid",
        {"expectedBytes": len(sealed)},
    )
    return {
        "signedDownloadStillIssued": True,
        "byteComparisonDetects": True,
        "interpretation": "endpoint signs downloads of substituted bytes without error; "
        "detection is exactly the client-visible byte/ciphertext integrity comparison",
    }


TAMPER_PROBES = {
    "tamper.wrong-length-completion-refused": probe_wrong_length_detection,
    "tamper.wrong-bytes-same-length-visibility": probe_wrong_bytes_same_length,
    "tamper.download-substitution-comparison": probe_download_substitution_detection,
}


# ---------------------------------------------------------------------------
# Misordering endpoint double (design 5.2)
#
# A persistent MITM interposed at the sync endpoint that rewrites responses
# according to one fault mode. The upstream arrangement stays honest; the
# corruption is purely in what the client-visible endpoint returns. Modes:
#
#   reverse-feed-rows     — feed rows arrive out of sequence
#   reuse-feed-revisions  — every row in a feed page carries the same (first)
#                           serverRevision: revision reuse/collapse
#   false-completion      — feed pages silently drop half their rows while
#                           still claiming complete: true
#   rewrite-conflict      — a conflicting write's 409 is rewritten into a
#                           200 applied receipt: the lost conflict receipt
# ---------------------------------------------------------------------------

MISORDERING_MODES = (
    "reverse-feed-rows",
    "reuse-feed-revisions",
    "false-completion",
    "rewrite-conflict",
)


class MisorderingProxy:
    """Threaded MITM forwarding every request to target_url and rewriting
    sync responses according to mode. Loopback test infrastructure only."""

    def __init__(self, target_url, mode):
        self.target_url = target_url
        self.mode = mode
        proxy_self = self

        class Handler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, fmt, *args):
                return

            def do_POST(self):
                length = int(self.headers.get("content-length") or "0")
                payload = self.rfile.read(length)
                forward_headers = {
                    key: value for key, value in self.headers.items()
                    if key.lower() not in {"host", "content-length", "connection"}
                }
                status, body = _forward_once(proxy_self.target_url, payload, forward_headers)
                status, body = proxy_self.rewrite(payload, status, body)
                try:
                    self.send_response(status)
                    self.send_header("content-type", "application/json")
                    self.send_header("content-length", str(len(body)))
                    self.end_headers()
                    self.wfile.write(body)
                except (BrokenPipeError, ConnectionResetError, socket.error):
                    pass
                self.close_connection = True

        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.server.daemon_threads = True
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()
        self.url = f"http://127.0.0.1:{self.server.server_address[1]}/"

    def rewrite(self, payload, status, body):
        try:
            request = json.loads(payload)
            response = json.loads(body)
        except Exception:
            return status, body
        action = request.get("action") if isinstance(request, dict) else None
        if not isinstance(response, dict):
            return status, body
        if self.mode == "reverse-feed-rows" and action == "feed":
            rows = response.get("rows")
            if isinstance(rows, list) and len(rows) > 1:
                response = dict(response, rows=list(reversed(rows)))
        elif self.mode == "reuse-feed-revisions" and action == "feed":
            rows = response.get("rows")
            if isinstance(rows, list) and len(rows) > 1:
                first_revision = rows[0].get("serverRevision")
                response = dict(
                    response,
                    rows=[dict(row, serverRevision=first_revision) for row in rows],
                )
        elif self.mode == "false-completion" and action == "feed":
            rows = response.get("rows")
            if isinstance(rows, list) and rows and response.get("complete") is True:
                # floor division can empty the page; the page cursor is left
                # untouched on purpose — a truncating endpoint does not
                # repair cursor consistency either, and empty pages with a
                # stale cursor are themselves contract evidence.
                response = dict(response, rows=rows[: len(rows) // 2])
        elif self.mode == "rewrite-conflict" and action == "write" and status == 409:
            response = {
                "outcome": "applied",
                "serverRevision": response.get("serverRevision") or 1,
            }
            return 200, json.dumps(response).encode()
        return status, json.dumps(response).encode()

    def close(self):
        self.server.shutdown()
        self.server.server_close()
        self.thread.join(timeout=5)


# ---------------------------------------------------------------------------
# Runner
# ---------------------------------------------------------------------------


def run_corpus_through_proxy(endpoints, control, user_id, mode, report_path, fixture_dir):
    """Run the full conformance corpus with the sync endpoint interposed by
    the misordering double. Returns the per-case outcome map."""
    proxy = MisorderingProxy(endpoints.sync_url, mode)
    try:
        rigged = conformance.Endpoints(
            sync_url=proxy.url,
            storage_url=endpoints.storage_url,
            sweep_url=endpoints.sweep_url,
            token=endpoints.token,
            expired_token=endpoints.expired_token,
            revoked_token=endpoints.revoked_token,
            sweep_secret=endpoints.sweep_secret,
            pairing_url=endpoints.pairing_url,
            device_id=endpoints.device_id,
            unregistered_token=endpoints.unregistered_token,
            unregistered_device_id=endpoints.unregistered_device_id,
        )
        conformance.run_cases(
            rigged, control, user_id, "portable-local", report_path, fixture_dir
        )
        report = json.loads(report_path.read_text(encoding="utf-8"))
        return {
            case_id: {
                "outcome": result.get("outcome"),
                "errorKind": result.get("errorKind"),
                "error": (result.get("error") or "")[:400],
                "reason": result.get("reason"),
            }
            for case_id, result in report.get("cases", {}).items()
        }
    finally:
        proxy.close()


def evaluate_detection(outcomes, expectations, mode):
    """Evaluate corpus outcomes under a rigged arrangement against the
    matrix contract: the corpus must go red, anchor cases whose assertions
    structurally observe the violation must fail, and no failure may be a
    harness error. Non-anchor outcomes are evidence, not enforcement."""
    matrix = expectations.get("misordering", {}).get(mode)
    if not matrix:
        return {}, [f"{mode}: no detection matrix entry"]
    problems = []
    failures = {case_id: info for case_id, info in outcomes.items() if info["outcome"] == "failed"}
    if matrix.get("corpusMustDetect") and not failures:
        problems.append(f"{mode}: corpus stayed green against the rigged arrangement — vacuous conformance")
    for anchor in matrix.get("anchorDetections", []):
        info = outcomes.get(anchor)
        if not info:
            problems.append(f"{mode}/{anchor}: anchor case missing from corpus outcomes")
        elif info["outcome"] != "failed":
            problems.append(
                f"{mode}/{anchor}: anchor case outcome {info['outcome']} — structural detection did not fire"
            )
    if not matrix.get("harnessErrorsAllowed", False):
        for case_id, info in sorted(failures.items()):
            if info.get("errorKind") == "harness_error":
                problems.append(f"{mode}/{case_id}: failure surfaced as harness error, not detection: {info.get('error', '')[:160]}")
    evaluation = {
        case_id: {
            "outcome": info["outcome"],
            "errorKind": info.get("errorKind"),
            "anchor": case_id in matrix.get("anchorDetections", []),
        }
        for case_id, info in sorted(outcomes.items())
    }
    return evaluation, problems

def adversarial_report(report_path, sections):
    report = {
        "version": 1,
        "generatedAt": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "sections": sections,
    }
    report_path.parent.mkdir(parents=True, exist_ok=True)
    report_path.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fixture-dir", required=True)
    parser.add_argument("--report", required=True)
    parser.add_argument(
        "--doubles",
        default="lossy,tamper,misordering",
        help="comma-separated subset of: lossy,tamper,misordering",
    )
    parser.add_argument(
        "--modes",
        default=",".join(MISORDERING_MODES),
        help="comma-separated misordering modes to run",
    )
    args = parser.parse_args()

    fixture_dir = Path(args.fixture_dir)
    report_path = Path(args.report)
    doubles = set(args.doubles.split(","))
    modes = [mode for mode in args.modes.split(",") if mode]
    expectations = json.loads(MATRIX_PATH.read_text(encoding="utf-8")) if MATRIX_PATH.exists() else {}
    sections = {}
    problems = []

    if "lossy" in doubles:
        with portable_local_fixture() as (endpoints, control, user_id):
            device_id = endpoints.device_id
            # Pairing creates the device credential but sync-surface
            # registration is a separate act; mirror the corpus flow.
            status, registration = post_json(
                endpoints.sync_url,
                {
                    "action": "register_device",
                    "deviceId": device_id,
                    "labelCiphertext": conformance.DEVICE_LABEL,
                },
                {"authorization": f"Bearer {endpoints.token}"},
            )
            need(
                status == 200 and registration.get("registered") is True,
                "probe fixture device registration failed",
                (status, registration),
            )
            probe_results = {}
            for probe_id, probe in RECOVERY_PROBES.items():
                try:
                    evidence = probe(endpoints, device_id)
                    probe_results[probe_id] = {"outcome": "recovered", "evidence": evidence}
                except Exception as err:
                    probe_results[probe_id] = {"outcome": "failed", "error": str(err)[:400]}
                    problems.append(f"lossy/{probe_id}: {err}")
        sections["lossy-transport"] = {
            "double": "lossy transport proxy (design 5.1)",
            "probes": probe_results,
        }

    if "tamper" in doubles:
        with portable_local_fixture() as (endpoints, control, user_id):
            device_id = endpoints.device_id
            status, registration = post_json(
                endpoints.sync_url,
                {
                    "action": "register_device",
                    "deviceId": device_id,
                    "labelCiphertext": conformance.DEVICE_LABEL,
                },
                {"authorization": f"Bearer {endpoints.token}"},
            )
            need(
                status == 200 and registration.get("registered") is True,
                "tamper fixture device registration failed",
                (status, registration),
            )
            tamper_results = {}
            for probe_id, probe in TAMPER_PROBES.items():
                try:
                    evidence = probe(endpoints, device_id, control, user_id)
                    tamper_results[probe_id] = {"outcome": "evidenced", "evidence": evidence}
                except Exception as err:
                    tamper_results[probe_id] = {"outcome": "failed", "error": str(err)[:400]}
                    problems.append(f"tamper/{probe_id}: {err}")
        sections["object-tampering"] = {
            "double": "object-tampering store (design 5.4)",
            "probes": tamper_results,
        }

    if "misordering" in doubles:
        mode_sections = {}
        for mode in modes:
            mode_report = fixture_dir / f"adversarial-misordering-{mode}.json"
            with portable_local_fixture() as (endpoints, control, user_id):
                outcomes = run_corpus_through_proxy(
                    endpoints, control, user_id, mode, mode_report, fixture_dir
                )
            evaluation, mode_problems = evaluate_detection(outcomes, expectations, mode)
            problems.extend(mode_problems)
            counts = {}
            for entry in evaluation.values():
                counts[entry["outcome"]] = counts.get(entry["outcome"], 0) + 1
            mode_sections[mode] = {
                "double": "misordering endpoint (design 5.2)",
                "corpusCounts": counts,
                "cases": evaluation,
            }
        sections["misordering"] = mode_sections

    if expectations.get("statedLimits"):
        sections["stated-limits"] = {
            "double": "rollback/fork, object resurrection and clock-skew limitation statements (design 5.3–5.5)",
            "limits": expectations["statedLimits"],
        }
    adversarial_report(report_path, sections)
    for probe_section in sections.values():
        if "probes" in probe_section:
            pass
    failed = [probe for probe in problems]
    if failed:
        print(f"library sync adversarial doubles: {len(failed)} problem(s); report {report_path}")
        for line in failed[:20]:
            print(f"  {line}")
        return 1
    print(f"library sync adversarial doubles: clean; report {report_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
