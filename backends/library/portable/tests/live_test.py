#!/usr/bin/env python3
"""Live smoke evidence for the portable Library endpoint.

This uses disposable PostgreSQL plus the test-only SigV4 object double. It is
portable-adapter evidence, not provider behavior or full DLS1 conformance.
"""
import base64
import hashlib
import json
import os
from pathlib import Path
import secrets
import shutil
import socket
import subprocess
import sys
import time
import urllib.error
import urllib.request
from http.server import ThreadingHTTPServer
import threading

ROOT = Path(__file__).resolve().parents[4]
sys.path.insert(0, str(ROOT / "backends/library/supabase/tests"))
from library_live_postgrest import ObjectStore, object_request  # noqa: E402

DENO = os.environ.get("DENO") or shutil.which("deno") or "/home/ubuntu/toolchain/deno/deno"
USER = "00000000-0000-0000-0000-000000000001"
DEVICE = "00000000-0000-0000-0000-000000000101"
ITEM = "00000000-0000-0000-0000-000000000201"
CHUNK = "a" * 64
DEVICE_LABEL = base64.b64encode(b"\x41" * 40).decode()


def free_port():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


def run(cmd, **kwargs):
    return subprocess.run(cmd, check=True, text=True, **kwargs)


def request(port, surface, action, token, **fields):
    body = dict(fields)
    body["action"] = action
    if action != "register_device":
        body.setdefault("deviceId", DEVICE)
    req = urllib.request.Request(
        f"http://127.0.0.1:{port}/{surface}",
        data=json.dumps(body).encode(),
        method="POST",
        headers={"content-type": "application/json", "authorization": f"Bearer {token}"},
    )
    try:
        with urllib.request.urlopen(req, timeout=15) as res:
            return res.status, json.loads(res.read())
    except urllib.error.HTTPError as err:
        return err.code, json.loads(err.read())

def sweep_request(port, secret, body=None):
    payload = b"" if body is None else json.dumps(body).encode()
    req = urllib.request.Request(
        f"http://127.0.0.1:{port}/sweep",
        data=payload,
        method="POST",
        headers={"content-type": "application/json", "x-library-sweep": secret},
    )
    try:
        with urllib.request.urlopen(req, timeout=15) as res:
            return res.status, json.loads(res.read())
    except urllib.error.HTTPError as err:
        return err.code, json.loads(err.read())


def psql(pg_uri, sql):
    env = os.environ.copy()
    subprocess.run(
        ["psql", pg_uri, "-v", "ON_ERROR_STOP=1", "-q", "-c", sql],
        check=True,
        env=env,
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


def main():
    suffix = f"{os.getpid()}-{int(time.time())}"
    pg = f"library-portable-pg-{suffix}"
    server = None
    objects = None
    try:
        subprocess.run(["docker", "rm", "-f", pg], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        run([
            "docker", "run", "--rm", "-d", "--name", pg,
            "-e", "POSTGRES_PASSWORD=test", "-p", "127.0.0.1::5432", "postgres:18",
        ], stdout=subprocess.DEVNULL)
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

        service_password = secrets.token_urlsafe(18)
        token = secrets.token_urlsafe(32)
        token_hash = hashlib.sha256(token.encode()).hexdigest()
        expired_token = secrets.token_urlsafe(32)
        expired_hash = hashlib.sha256(expired_token.encode()).hexdigest()
        revoked_token = secrets.token_urlsafe(32)
        revoked_hash = hashlib.sha256(revoked_token.encode()).hexdigest()
        psql(admin_uri, f"alter role service_role login password '{service_password}';")
        # The endpoint must not inherit operator/database display settings.
        psql(admin_uri, "alter database postgres set DateStyle = 'SQL, DMY';")
        psql(admin_uri, (
            "select public.library_portable_provision_member("
            f"'{USER}', '{token_hash}', null);"
        ))
        psql(admin_uri, (
            "select public.library_portable_provision_member("
            f"'{USER}', '{expired_hash}', now() - interval '1 second');"
        ))
        psql(admin_uri, (
            "select public.library_portable_provision_member("
            f"'{USER}', '{revoked_hash}', null);"
        ))
        psql(admin_uri, (
            "update public.library_portable_tokens set revoked_at = now() "
            f"where token_hash = '{revoked_hash}';"
        ))

        object_port = free_port()
        objects = ThreadingHTTPServer(("127.0.0.1", object_port), ObjectStore)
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
            "LIBRARY_SWEEP_SECRET": "portable-live-sweep-secret",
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

        status, unauthenticated = request(portable_port, "storage", "open_upload", "wrong-token")
        assert (status, unauthenticated.get("error")) == (401, "not_signed_in"), (status, unauthenticated)
        for expired_or_revoked in (expired_token, revoked_token):
            status, inactive = request(portable_port, "sync", "feed", expired_or_revoked, cursor=0)
            assert (status, inactive.get("error")) == (401, "not_signed_in"), (status, inactive)
        status, unregistered = request(
            portable_port, "storage", "open_upload", token,
            opId="00000000-0000-0000-0000-000000000399",
            itemId=ITEM,
            expectedChunks=1,
            totalSealedBytes=64,
        )
        assert (status, unregistered.get("error")) == (403, "device_not_registered"), (status, unregistered)

        status, registered = request(
            portable_port, "sync", "register_device", token,
            deviceId=DEVICE,
            labelCiphertext=DEVICE_LABEL,
        )
        assert status == 200 and registered["registered"], (status, registered)
        status, repeated_registration = request(
            portable_port, "sync", "register_device", token,
            deviceId=DEVICE,
            labelCiphertext=DEVICE_LABEL,
        )
        assert status == 200 and repeated_registration == registered, (status, repeated_registration)

        sealed = bytes((index * 7) % 256 for index in range(64))
        open_body = dict(
            opId="00000000-0000-0000-0000-000000000401",
            itemId=ITEM,
            expectedChunks=1,
            totalSealedBytes=len(sealed),
        )
        status, opened = request(portable_port, "storage", "open_upload", token, **open_body)
        assert status == 200 and opened["ok"], (status, opened)
        manifest = opened["manifestId"]
        status, open_retry = request(portable_port, "storage", "open_upload", token, **open_body)
        assert status == 200 and open_retry["manifestId"] == manifest, (status, open_retry)
        altered = dict(open_body, totalSealedBytes=len(sealed) + 1)
        status, open_conflict = request(portable_port, "storage", "open_upload", token, **altered)
        assert (status, open_conflict.get("error")) == (409, "operation_conflict"), (status, open_conflict)

        status, added = request(
            portable_port, "storage", "add_chunks", token,
            manifestId=manifest,
            chunks=[{"chunkId": CHUNK, "sealedBytes": len(sealed)}],
        )
        assert status == 200 and added["inserted"] == 1, (status, added)
        status, signed = request(
            portable_port, "storage", "sign_upload", token,
            manifestId=manifest,
            chunkId=CHUNK,
        )
        assert status == 200 and signed["alreadyPresent"] is False, (status, signed)
        put_status, _, _ = object_request("PUT", signed["url"], sealed)
        assert put_status == 200, put_status
        status, completed = request(
            portable_port, "storage", "complete_chunk", token,
            manifestId=manifest,
            chunkId=CHUNK,
        )
        assert status == 200 and completed["sealedBytes"] == len(sealed), (status, completed)
        status, completed_retry = request(
            portable_port, "storage", "complete_chunk", token,
            manifestId=manifest,
            chunkId=CHUNK,
        )
        assert status == 200 and completed_retry == completed, (status, completed_retry)
        status, committed = request(
            portable_port, "storage", "commit_upload", token,
            manifestId=manifest,
        )
        assert status == 200 and committed["committed"], (status, committed)

        record_ciphertext = base64.b64encode(b"R" * 40).decode()
        write_body = dict(
            opId="00000000-0000-0000-0000-000000000701",
            targetKind="item",
            targetId=ITEM,
            writeKind="upsert",
            baseRevision=None,
            ciphertext=record_ciphertext,
            manifestId=manifest,
        )
        status, written = request(portable_port, "sync", "write", token, **write_body)
        assert status == 200 and written["outcome"] == "applied" and written["serverRevision"] == 1, (status, written)
        status, write_retry = request(portable_port, "sync", "write", token, **write_body)
        assert status == 200 and write_retry == written, (status, write_retry)
        status, feed = request(portable_port, "sync", "feed", token, cursor=0, limit=50)
        assert status == 200 and feed["complete"] and len(feed["rows"]) == 1, (status, feed)
        assert feed["rows"][0]["ciphertext"] == record_ciphertext, feed
        status, metadata = request(portable_port, "sync", "export", token, cursor=0)
        assert status == 200 and metadata["ok"] and metadata["storedBytes"] == len(sealed), (status, metadata)

        status, cleanup = request(
            portable_port, "storage", "cleanup_status", token,
            itemIds=[ITEM],
        )
        assert status == 200 and cleanup["items"] == [{"itemId": ITEM, "itemRemaining": 0}], (status, cleanup)

        status, download = request(portable_port, "storage", "sign_download", token, chunkId=CHUNK)
        assert status == 200 and download["sealedBytes"] == len(sealed), (status, download)
        get_status, got, _ = object_request("GET", download["url"])
        assert get_status == 200 and got == sealed, (get_status, len(got))

        status, unauthorized_sweep = sweep_request(portable_port, "wrong-secret", {})
        assert (status, unauthorized_sweep.get("error")) == (401, "not_authorized"), (status, unauthorized_sweep)
        status, swept = sweep_request(portable_port, "portable-live-sweep-secret", {})
        assert status == 200 and swept["ok"] and swept["expiredUploads"] == 0, (status, swept)

        erasure_op = "00000000-0000-0000-0000-000000000901"
        status, erasing = request(portable_port, "storage", "erase_account", token, operationId=erasure_op)
        assert status == 202 and erasing["erased"] and erasing["stage"] == "objects_pending", (status, erasing)
        assert erasing["chunkCount"] == 1 and erasing["sealedBytes"] == len(sealed), erasing
        owner_prefix = f"/library-live/owner/{USER}/chunks/"
        assert any(key.startswith(owner_prefix) for key in ObjectStore.objects), "signed object was deleted before its drain window"
        psql(admin_uri, (
            "update public.shelf_object_deletions set not_before = now() - interval '1 minute' "
            f"where user_id = '{USER}';"
        ))
        status, erased = request(portable_port, "storage", "erase_account", token, operationId=erasure_op)
        assert status == 200 and erased["erased"] and erased["stage"] == "finished", (status, erased)
        assert erased["chunkCount"] == 1 and erased["deletedObjects"] >= 1, erased
        assert not any(key.startswith(owner_prefix) for key in ObjectStore.objects), "erasure left a chunk object"
        assert psql_scalar(admin_uri, f"select count(*) from auth.users where id = '{USER}'") == "0"
        assert psql_scalar(admin_uri, f"select count(*) from public.library_portable_tokens where user_id = '{USER}'") == "0"

        status, unauthenticated_retry = request(portable_port, "storage", "erase_account", "", operationId=erasure_op)
        assert status == 200 and unauthenticated_retry["erased"] and unauthenticated_retry["stage"] == "finished", (status, unauthenticated_retry)
        assert unauthenticated_retry["deletedObjects"] == 0, unauthenticated_retry
        status, no_receipt = request(
            portable_port, "storage", "erase_account", "",
            operationId="00000000-0000-0000-0000-000000000902",
        )
        assert (status, no_receipt.get("error")) == (401, "not_signed_in"), (status, no_receipt)
        status, erased_token = request(portable_port, "sync", "feed", token, cursor=0)
        assert (status, erased_token.get("error")) == (401, "not_signed_in"), (status, erased_token)

        print("LIBRARY PORTABLE LIVE SMOKE PASSED")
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


if __name__ == "__main__":
    main()
