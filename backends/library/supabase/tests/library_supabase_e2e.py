#!/usr/bin/env python3
"""End-to-end Library ciphertext evidence against `supabase start`.

The database, Auth, Kong and PostgREST are the CLI's real local stack. The two
edge handlers run from source on the host so the plaintext local object-store
endpoint remains loopback-only, as the endpoint's production fail-closed S3
configuration requires. The object store is a pinned VersityGW POSIX-backed
S3-compatible server in a disposable Docker container and volume. It is not
Supabase Storage and is not evidence about B2 behavior.
"""
import base64
import http.client
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
sys.path.insert(0, str(Path(__file__).resolve().parent))
from library_live_postgrest import crypto_fixture, object_request  # noqa: E402

ROOT = Path(__file__).resolve().parents[4]
PROJECT = ROOT / "backends/library"
FUNCTIONS = PROJECT / "supabase/functions"
OBJECT_PORT = 43190
STORAGE_EDGE_PORT = 44189
SYNC_EDGE_PORT = 44191
DEVICE_FIRST = "00000000-0000-0000-0000-000000000101"
DEVICE_SECOND = "00000000-0000-0000-0000-000000000102"
DEVICE_THIRD = "00000000-0000-0000-0000-000000000103"
DEVICE_REPLACEMENT = "00000000-0000-0000-0000-000000000104"
DEVICE_LABEL = base64.b64encode(b"\x41" * 40).decode()
RENAMED_DEVICE_LABEL = base64.b64encode(b"\x42" * 40).decode()
DENO = os.environ.get("DENO") or shutil.which("deno") or "/home/ubuntu/toolchain/deno/deno"
VGW_IMAGE = os.environ.get(
    "LIBRARY_E2E_S3_IMAGE",
    "versity/versitygw@sha256:6c597c8e9f7aa4ea25ebc1c414349949d1b385a08eac84705e1ec2a876bb8158",
)


def docker(args, check=True):
    result = subprocess.run(
        ["docker", *args], text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
    )
    if check and result.returncode != 0:
        raise RuntimeError(f"docker {' '.join(args)} failed\n{result.stdout}")
    return result


def wait_s3():
    url = f"http://127.0.0.1:{OBJECT_PORT}/"
    for _ in range(100):
        try:
            urllib.request.urlopen(url, timeout=2)
            return
        except urllib.error.HTTPError:
            return
        except Exception:
            time.sleep(0.2)
    raise RuntimeError("local S3-compatible server did not become ready")


def supabase_cli():
    if os.environ.get("SUPABASE_CLI"):
        return os.environ["SUPABASE_CLI"]
    found = shutil.which("supabase")
    if found:
        return found
    local = Path(
        "/home/ubuntu/toolchain/supabase-cli/node_modules/@supabase/cli-linux-x64/bin/supabase"
    )
    if local.exists():
        return str(local)
    raise RuntimeError("Supabase CLI 3.7.0+ is required for this disposable local-stack test")


def cli(args, check=True):
    env = os.environ.copy()
    node = "/home/ubuntu/.nvm/versions/node/v24.22.3/bin"
    env["PATH"] = node + os.pathsep + env.get("PATH", "")
    result = subprocess.run(
        [supabase_cli(), *args], cwd=PROJECT, env=env,
        text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
    )
    if check and result.returncode != 0:
        raise RuntimeError(f"supabase {' '.join(args)} failed\n{result.stdout}")
    return result


def status_or_none():
    result = cli(["status", "-o", "json"], check=False)
    if result.returncode != 0:
        return None
    try:
        return json.loads(result.stdout)
    except json.JSONDecodeError:
        return None


def http_json(method, url, body=None, headers=None, timeout=10):
    payload = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(
        url, data=payload, method=method,
        headers={"content-type": "application/json", **(headers or {})},
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as res:
            raw = res.read()
            return res.status, json.loads(raw) if raw else {}
    except urllib.error.HTTPError as err:
        raw = err.read()
        try:
            parsed = json.loads(raw)
        except json.JSONDecodeError:
            parsed = {"raw": raw.decode(errors="replace")}
        return err.code, parsed


def edge_request(port, action, token, **fields):
    body = dict(fields)
    body["action"] = action
    if action != "register_device":
        body.setdefault("deviceId", DEVICE_FIRST)
    req = urllib.request.Request(
        f"http://127.0.0.1:{port}/",
        data=json.dumps(body).encode(), method="POST",
        headers={"content-type": "application/json", "authorization": f"Bearer {token}"},
    )
    try:
        with urllib.request.urlopen(req, timeout=20) as res:
            return res.status, json.loads(res.read())
    except urllib.error.HTTPError as err:
        return err.code, json.loads(err.read())


def wait_edge(port, token):
    for _ in range(80):
        try:
            status, _ = edge_request(port, "feed" if port == SYNC_EDGE_PORT else "open_upload", token)
            if status in {400, 401}:
                return
        except Exception:
            pass
        time.sleep(0.2)
    raise RuntimeError(f"edge server on {port} did not become ready")


def main():
    started_stack = False
    crypto_temp = None
    storage_edge = None
    sync_edge = None
    s3_container = None
    s3_volume = None
    try:
        status = status_or_none()
        if status is None:
            cli(["start"])
            started_stack = True
            status = status_or_none()
        if not status:
            raise RuntimeError("supabase start did not report a local status")

        reset = cli(["db", "reset"])
        for migration in (
            "20261217000000_library_schema.sql",
            "20261217010000_library_storage.sql",
            "20261217020000_library_sync.sql",
            "20261217030000_library_sync_base64.sql",
            "20261217040000_library_devices.sql",
            "20261217050000_library_export_erasure.sql",
            "20261217060000_library_erasure_reprovision.sql",
            "20261217070000_library_lifecycle.sql",
            "20261217080000_library_recovery_key.sql",
            "20261217090000_library_sweep_schedule.sql",
            "20261217100000_library_recompaction.sql",
            "20261217110000_library_item_chunk_generations.sql",
            "20261217120000_library_committed_upload_lifecycle.sql",
            "20261217130000_library_item_object_cleanup.sql",
            "20261217140000_library_replacement_object_cleanup.sql",
            "20261218000000_library_device_rename.sql",
            "20261218010000_library_auth_erasure.sql",
            "20261219000000_library_device_revocation.sql",
            "20261219010000_library_generation_deletion.sql",
            "20261219020000_library_upload_quota_reservation.sql",
            "20261221000000_library_metadata_usage.sql",
        ):
            if migration not in reset.stdout:
                raise RuntimeError(f"supabase db reset did not apply {migration}\n{reset.stdout}")
        print("SUPABASE LOCAL DB RESET PASSED")

        password = "library-local-e2e-password"
        email = "library-e2e@example.test"
        headers = {
            "apikey": status["SERVICE_ROLE_KEY"],
            "authorization": f"Bearer {status['SERVICE_ROLE_KEY']}",
        }
        code, created = http_json(
            "POST", f"{status['API_URL']}/auth/v1/admin/users",
            {"email": email, "password": password, "email_confirm": True}, headers,
        )
        if code not in {200, 201} or not created.get("id"):
            raise RuntimeError(f"local Auth user creation failed: {code} {created}")
        user_id = created["id"]
        code, session = http_json(
            "POST", f"{status['API_URL']}/auth/v1/token?grant_type=password",
            {"email": email, "password": password},
            {"apikey": status["ANON_KEY"]},
        )
        if code != 200 or not session.get("access_token"):
            raise RuntimeError(f"local Auth password sign-in failed: {code} {session}")
        member = session["access_token"]
        print("SUPABASE LOCAL AUTH PASSED")

        code, account = http_json(
            "POST", f"{status['REST_URL']}/shelf_accounts", {"user_id": user_id},
            {
                "apikey": status["SERVICE_ROLE_KEY"],
                "authorization": f"Bearer {status['SERVICE_ROLE_KEY']}",
                "prefer": "return=minimal",
            },
        )
        if code not in {201, 204, 409}:
            raise RuntimeError(f"service-role account provisioning failed: {code} {account}")

        crypto_temp, source_path, packed_path, fixture = crypto_fixture()
        suffix = f"{os.getpid()}-{int(time.time())}"
        s3_container = f"library-s3-e2e-{suffix}"
        s3_volume = f"library-s3-e2e-{suffix}"
        docker(["volume", "create", s3_volume])
        docker([
            "run", "-d", "--name", s3_container,
            "-p", f"127.0.0.1:{OBJECT_PORT}:7070",
            "-v", f"{s3_volume}:/data", VGW_IMAGE,
            "--access", "localkey", "--secret", "localsecret", "--region", "ca-east-006",
            "posix", "/data",
        ])
        wait_s3()
        docker(["exec", s3_container, "mkdir", "-p", "/data/library-live"])

        edge_env = os.environ.copy()
        edge_env.update({
            "SUPABASE_URL": status["API_URL"],
            "SUPABASE_SERVICE_ROLE_KEY": status["SERVICE_ROLE_KEY"],
            "SUPABASE_ANON_KEY": status["ANON_KEY"],
            "LIBRARY_S3_ENDPOINT": f"http://127.0.0.1:{OBJECT_PORT}",
            "LIBRARY_S3_BUCKET": "library-live",
            "LIBRARY_S3_REGION": "ca-east-006",
            "LIBRARY_S3_ACCESS_KEY_ID": "localkey",
            "LIBRARY_S3_SECRET_ACCESS_KEY": "localsecret",
            "LIBRARY_LIVE_EDGE_PORT": str(STORAGE_EDGE_PORT),
            "LIBRARY_SYNC_LIVE_EDGE_PORT": str(SYNC_EDGE_PORT),
        })
        storage_edge = subprocess.Popen([
            DENO, "run", "--allow-env", "--allow-net=127.0.0.1",
            str(FUNCTIONS / "library-storage/live_server.ts"),
        ], cwd=FUNCTIONS, env=edge_env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        sync_edge = subprocess.Popen([
            DENO, "run", "--allow-env", "--allow-net=127.0.0.1",
            str(FUNCTIONS / "library-sync/live_server.ts"),
        ], cwd=FUNCTIONS, env=edge_env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        wait_edge(STORAGE_EDGE_PORT, "bad-token")
        wait_edge(SYNC_EDGE_PORT, "bad-token")

        status_code, unregistered = edge_request(
            STORAGE_EDGE_PORT, "open_upload", member,
            opId="00000000-0000-0000-0000-000000000399",
            itemId="00000000-0000-0000-0000-000000000299",
            expectedChunks=1, totalSealedBytes=43,
        )
        assert (status_code, unregistered.get("error")) == (403, "device_not_registered"), (status_code, unregistered)
        for device in (DEVICE_FIRST, DEVICE_SECOND):
            status_code, registered = edge_request(
                SYNC_EDGE_PORT, "register_device", member,
                deviceId=device, labelCiphertext=DEVICE_LABEL,
            )
            assert status_code == 200 and registered["registered"], (status_code, registered)
            status_code, retried_registration = edge_request(
                SYNC_EDGE_PORT, "register_device", member,
                deviceId=device, labelCiphertext=DEVICE_LABEL,
            )
            assert status_code == 200 and retried_registration == registered, (status_code, retried_registration)
        print("LIBRARY SUPABASE DEVICE IDENTITIES PASSED")

        rename_body = dict(
            opId="00000000-0000-0000-0000-000000000304",
            targetDeviceId=DEVICE_SECOND,
            labelCiphertext=RENAMED_DEVICE_LABEL,
        )
        status_code, renamed = edge_request(SYNC_EDGE_PORT, "rename_device", member, **rename_body)
        assert status_code == 200 and renamed["renamed"] and renamed["outcome"] == "renamed", (status_code, renamed)
        status_code, rename_retry = edge_request(SYNC_EDGE_PORT, "rename_device", member, **rename_body)
        assert status_code == 200 and rename_retry["renamed"] and rename_retry["outcome"] == "replayed", (status_code, rename_retry)
        status_code, rename_conflict = edge_request(
            SYNC_EDGE_PORT, "rename_device", member,
            opId="00000000-0000-0000-0000-000000000304",
            targetDeviceId=DEVICE_SECOND,
            labelCiphertext=DEVICE_LABEL,
        )
        assert (status_code, rename_conflict.get("error")) == (409, "operation_conflict"), (status_code, rename_conflict)
        print("LIBRARY SUPABASE DEVICE RENAME PASSED")

        status_code, third_registered = edge_request(
            SYNC_EDGE_PORT, "register_device", member,
            deviceId=DEVICE_THIRD, labelCiphertext=DEVICE_LABEL,
        )
        assert status_code == 200 and third_registered["registered"], (status_code, third_registered)
        revoke_body = dict(
            opId="00000000-0000-0000-0000-000000000306",
            targetDeviceId=DEVICE_THIRD,
        )
        status_code, revoked = edge_request(SYNC_EDGE_PORT, "revoke_device", member, **revoke_body)
        assert status_code == 200 and revoked["revoked"] and revoked["outcome"] == "revoked", (status_code, revoked)
        status_code, revoke_retry = edge_request(SYNC_EDGE_PORT, "revoke_device", member, **revoke_body)
        assert status_code == 200 and revoke_retry["revoked"] and revoke_retry["outcome"] == "replayed", (status_code, revoke_retry)
        status_code, revoke_conflict = edge_request(
            SYNC_EDGE_PORT, "revoke_device", member,
            opId="00000000-0000-0000-0000-000000000306",
            targetDeviceId=DEVICE_SECOND,
        )
        assert (status_code, revoke_conflict.get("error")) == (409, "operation_conflict"), (status_code, revoke_conflict)
        status_code, revoked_feed = edge_request(
            SYNC_EDGE_PORT, "feed", member, deviceId=DEVICE_THIRD, cursor=0,
        )
        assert (status_code, revoked_feed.get("error")) == (403, "device_not_registered"), (status_code, revoked_feed)
        status_code, replacement_registered = edge_request(
            SYNC_EDGE_PORT, "register_device", member,
            deviceId=DEVICE_REPLACEMENT, labelCiphertext=DEVICE_LABEL,
        )
        assert status_code == 200 and replacement_registered["registered"], (status_code, replacement_registered)
        status_code, replacement_feed = edge_request(
            SYNC_EDGE_PORT, "feed", member, deviceId=DEVICE_REPLACEMENT, cursor=0,
        )
        assert status_code == 200 and replacement_feed["ok"], (status_code, replacement_feed)
        print("LIBRARY SUPABASE DEVICE REVOCATION PASSED")

        recovery_ciphertext = base64.b64encode(b"\x51" * 100).decode()
        recovery_body = dict(
            opId="00000000-0000-0000-0000-000000000305", ciphertext=recovery_ciphertext,
        )
        status_code, recovery = edge_request(
            SYNC_EDGE_PORT, "put_recovery_key", member, **recovery_body,
        )
        assert status_code == 200 and recovery["stored"] and recovery["outcome"] == "inserted", (status_code, recovery)
        status_code, recovery_retry = edge_request(
            SYNC_EDGE_PORT, "put_recovery_key", member, **recovery_body,
        )
        assert status_code == 200 and recovery_retry == recovery, (status_code, recovery_retry)
        status_code, recovery_conflict = edge_request(
            SYNC_EDGE_PORT, "put_recovery_key", member,
            opId="00000000-0000-0000-0000-000000000305",
            ciphertext=base64.b64encode(b"\x52" * 100).decode(),
        )
        assert (status_code, recovery_conflict.get("error")) == (409, "operation_conflict"), (status_code, recovery_conflict)
        print("LIBRARY SUPABASE RECOVERY ENVELOPE PASSED")

        item = fixture["item_id"]
        chunk_ids = [chunk["id"] for chunk in fixture["chunks"]]
        ciphertexts = {chunk: (packed_path / "chunks" / chunk).read_bytes() for chunk in chunk_ids}
        total_sealed = sum(len(ciphertext) for ciphertext in ciphertexts.values())
        op = "00000000-0000-0000-0000-000000000401"
        status_code, opened = edge_request(
            STORAGE_EDGE_PORT, "open_upload", member, opId=op, itemId=item,
            expectedChunks=len(chunk_ids), totalSealedBytes=total_sealed,
        )
        assert status_code == 200 and opened["ok"], (status_code, opened)
        manifest = opened["manifestId"]
        status_code, retry = edge_request(
            STORAGE_EDGE_PORT, "open_upload", member, opId=op, itemId=item,
            expectedChunks=len(chunk_ids), totalSealedBytes=total_sealed,
        )
        assert status_code == 200 and retry["manifestId"] == manifest, (status_code, retry)
        status_code, added = edge_request(
            STORAGE_EDGE_PORT, "add_chunks", member, manifestId=manifest,
            chunks=[
                {"chunkId": chunk, "sealedBytes": len(ciphertexts[chunk])}
                for chunk in chunk_ids
            ],
        )
        assert status_code == 200 and added["inserted"] == len(chunk_ids), (status_code, added)

        for index, (chunk, ciphertext) in enumerate(ciphertexts.items()):
            status_code, signed = edge_request(
                STORAGE_EDGE_PORT, "sign_upload", member, manifestId=manifest, chunkId=chunk,
            )
            assert status_code == 200 and signed["ok"] and not signed["alreadyPresent"], (status_code, signed)
            tampered = signed["url"][:-1] + ("0" if signed["url"][-1] != "0" else "1")
            tampered_status, _, _ = object_request("PUT", tampered, ciphertext)
            assert tampered_status == 403, tampered_status
            if index == 0:
                # Stop the real object server between signing and landing, then
                # retry the same signed operation after restart. This is a
                # service/network cut, not a discarded partial-object fixture.
                docker(["stop", s3_container])
                cut = False
                try:
                    object_request("PUT", signed["url"], ciphertext)
                except (urllib.error.URLError, ConnectionError, http.client.HTTPException):
                    cut = True
                assert cut, "stopping the object server did not fail the first PUT"
                docker(["start", s3_container])
                wait_s3()
            put_status, _, _ = object_request("PUT", signed["url"], ciphertext)
            assert put_status == 200, put_status
            status_code, completed = edge_request(
                STORAGE_EDGE_PORT, "complete_chunk", member, manifestId=manifest, chunkId=chunk,
            )
            assert status_code == 200 and completed["sealedBytes"] == len(ciphertext), (status_code, completed)
            status_code, completed_retry = edge_request(
                STORAGE_EDGE_PORT, "complete_chunk", member, manifestId=manifest, chunkId=chunk,
            )
            assert status_code == 200 and completed_retry == completed, (status_code, completed_retry)
        status_code, committed = edge_request(
            STORAGE_EDGE_PORT, "commit_upload", member, manifestId=manifest,
        )
        assert status_code == 200 and committed["committed"], (status_code, committed)
        print("LIBRARY SUPABASE RESUMABLE UPLOAD PASSED")

        record_ciphertext = base64.b64encode((packed_path / "record.bin").read_bytes()).decode()
        write_body = dict(
            opId="00000000-0000-0000-0000-000000000701", targetKind="item", targetId=item,
            writeKind="upsert", baseRevision=None, ciphertext=record_ciphertext, manifestId=manifest,
        )
        status_code, written = edge_request(SYNC_EDGE_PORT, "write", member, **write_body)
        assert status_code == 200 and written["outcome"] == "applied" and written["serverRevision"] == 1, (status_code, written)
        status_code, retried = edge_request(SYNC_EDGE_PORT, "write", member, **write_body)
        assert status_code == 200 and retried == written, (status_code, retried)
        status_code, feed = edge_request(
            SYNC_EDGE_PORT, "feed", member, cursor=0, limit=50, deviceId=DEVICE_SECOND,
        )
        assert status_code == 200 and feed["complete"] and len(feed["rows"]) == 1, (status_code, feed)
        row = feed["rows"][0]
        assert row["serverRevision"] == 1 and row["targetId"] == item and not row["tombstoned"], row
        assert row["ciphertext"] == record_ciphertext, "feed ciphertext is not canonical byte-for-byte transport"

        # The receiving device is a fresh registered key-holding client context:
        # it has no local plaintext or chunk files and reconstructs only from
        # the sync row plus short-lived object URLs. The pairing/check-code flow
        # that carries the library key to it remains future product scope; this
        # fixture injects the packed fixture key only to validate the backend path.
        download_dir = crypto_temp / "second-device"
        (download_dir / "chunks").mkdir(parents=True)
        (download_dir / "record.bin").write_bytes(base64.b64decode(row["ciphertext"]))
        for chunk in chunk_ids:
            status_code, signed_download = edge_request(
                STORAGE_EDGE_PORT, "sign_download", member, chunkId=chunk,
                deviceId=DEVICE_SECOND,
            )
            assert status_code == 200 and signed_download["sealedBytes"] == len(ciphertexts[chunk]), (status_code, signed_download)
            get_status, sealed, _ = object_request("GET", signed_download["url"])
            assert get_status == 200 and sealed == ciphertexts[chunk], (chunk, get_status)
            (download_dir / "chunks" / chunk).write_bytes(sealed)
        cargo = shutil.which("cargo") or "/home/ubuntu/.cargo/bin/cargo"
        verify = subprocess.run([
            cargo, "run", "-q", "-p", "dutiva-core", "--features", "library",
            "--example", "library-hosted-e2e-crypto", "--", "verify",
            str(source_path), str(packed_path / "fixture.json"), str(download_dir),
        ], cwd=ROOT, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        assert verify.returncode == 0 and "CRYPTO VERIFY PASSED" in verify.stdout, verify.stdout
        print("LIBRARY SUPABASE SECOND DEVICE DECRYPT PASSED")

        # Export is the member-visible ciphertext path, not plaintext server
        # access: sync rows carry sealed records, metadata carries encrypted
        # labels/recovery material, and object pages carry opaque chunk ids with
        # short-lived signed GET URLs.
        status_code, exported = edge_request(
            SYNC_EDGE_PORT, "export", member, cursor=0, limit=50, deviceId=DEVICE_SECOND,
        )
        assert status_code == 200 and exported["complete"], (status_code, exported)
        assert [row["serverRevision"] for row in exported["rows"]] == [1], exported
        assert exported["rows"][0]["ciphertext"] == record_ciphertext, exported
        assert exported["allowanceBytes"] == 5000000000, exported
        assert exported["storedBytes"] == total_sealed, exported
        assert exported["metadataBytes"] == len(base64.b64decode(record_ciphertext)), exported
        assert len(exported["devices"]) == 4, exported
        exported_labels = {row["deviceId"]: row["labelCiphertext"] for row in exported["devices"]}
        assert exported_labels[DEVICE_SECOND] == RENAMED_DEVICE_LABEL, exported_labels
        revoked_rows = {row["deviceId"]: row["revokedAt"] for row in exported["devices"]}
        assert revoked_rows[DEVICE_THIRD] is not None, revoked_rows
        assert (
            revoked_rows[DEVICE_FIRST] is None
            and revoked_rows[DEVICE_SECOND] is None
            and revoked_rows[DEVICE_REPLACEMENT] is None
        ), revoked_rows
        assert exported["recoveryKey"]["format"] == 1, exported
        assert exported["recoveryKey"]["ciphertext"] == recovery_ciphertext, exported
        exported_chunks = {}
        after_chunk = None
        while True:
            page_fields = {"limit": 2}
            if after_chunk is not None:
                page_fields["afterChunkId"] = after_chunk
            status_code, page = edge_request(STORAGE_EDGE_PORT, "export_chunks", member, **page_fields)
            assert status_code == 200, (status_code, page)
            for entry in page["chunks"]:
                chunk = entry["chunkId"]
                assert chunk not in exported_chunks, "export repeated a chunk"
                get_status, sealed, _ = object_request("GET", entry["url"])
                assert get_status == 200, (chunk, get_status)
                assert sealed == ciphertexts[chunk] and len(sealed) == entry["sealedBytes"], chunk
                exported_chunks[chunk] = entry["url"]
            if page["complete"]:
                break
            after_chunk = page["cursor"]
        assert set(exported_chunks) == set(chunk_ids), exported_chunks.keys()
        print("LIBRARY SUPABASE EXPORT PASSED")

        erasure_op = "00000000-0000-0000-0000-000000000901"
        status_code, erased = edge_request(
            STORAGE_EDGE_PORT, "erase_account", member, operationId=erasure_op,
        )
        assert status_code == 202 and erased["erased"] and erased["stage"] == "objects_pending", (status_code, erased)
        assert erased["chunkCount"] == len(chunk_ids) and erased["sealedBytes"] == total_sealed, erased
        assert erased["deletedObjects"] == 0, erased
        service_headers = {
            "apikey": status["SERVICE_ROLE_KEY"],
            "authorization": f"Bearer {status['SERVICE_ROLE_KEY']}",
        }
        patch_code, patch_rows = http_json(
            "PATCH", f"{status['REST_URL']}/shelf_object_deletions?user_id=eq.{user_id}",
            {"not_before": "2000-01-01T00:00:00Z"}, service_headers,
        )
        assert patch_code in {200, 204}, (patch_code, patch_rows)
        status_code, erasure_retry = edge_request(
            STORAGE_EDGE_PORT, "erase_account", member, operationId=erasure_op,
        )
        assert status_code == 200 and erasure_retry["erased"] and erasure_retry["stage"] == "finished", (status_code, erasure_retry)
        assert erasure_retry["chunkCount"] == len(chunk_ids), erasure_retry
        assert erasure_retry["deletedObjects"] == len(chunk_ids), erasure_retry
        for chunk, url in exported_chunks.items():
            get_status, _, _ = object_request("GET", url)
            assert get_status in {403, 404}, (chunk, get_status)
        # Finishing the receipt deletes the Auth identity in the same database
        # transaction. A lost response is therefore retried by the random
        # bearer operation id alone; the deleted session cannot authenticate.
        status_code, erasure_retry = edge_request(
            STORAGE_EDGE_PORT, "erase_account", "", operationId=erasure_op,
        )
        assert status_code == 200 and erasure_retry["erased"] and erasure_retry["stage"] == "finished", (status_code, erasure_retry)
        assert erasure_retry["chunkCount"] == len(chunk_ids) and erasure_retry["deletedObjects"] == 0, erasure_retry
        code, gone = http_json(
            "GET", f"{status['API_URL']}/auth/v1/admin/users/{user_id}",
            None, headers,
        )
        assert code == 404, (code, gone)
        status_code, no_receipt = edge_request(
            STORAGE_EDGE_PORT, "erase_account", "",
            operationId="00000000-0000-0000-0000-000000000902",
        )
        assert (status_code, no_receipt.get("error")) == (401, "not_signed_in"), (status_code, no_receipt)
        for table in (
            "shelf_accounts", "shelf_devices", "shelf_keys", "shelf_items",
            "shelf_collections", "shelf_sync_operations", "shelf_chunks",
            "shelf_item_chunks", "shelf_manifests", "shelf_manifest_chunks",
            "shelf_usage", "shelf_rate_windows", "shelf_object_deletions",
        ):
            code, rows = http_json(
                "GET", f"{status['REST_URL']}/{table}?user_id=eq.{user_id}",
                None, service_headers,
            )
            assert code == 200 and rows == [], (table, code, rows)
        code, receipts = http_json(
            "GET", f"{status['REST_URL']}/shelf_erasure_operations?user_id=eq.{user_id}",
            None, service_headers,
        )
        assert code == 200 and len(receipts) == 1 and receipts[0]["stage"] == "finished", (code, receipts)
        print("LIBRARY SUPABASE ERASURE PASSED")
        print("LIBRARY SUPABASE END TO END PASSED")
    finally:
        for process in (storage_edge, sync_edge):
            if process is not None:
                process.terminate()
                try:
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    process.kill()
        if s3_container is not None:
            docker(["rm", "-f", s3_container], check=False)
        if s3_volume is not None:
            docker(["volume", "rm", s3_volume], check=False)
        if crypto_temp is not None:
            shutil.rmtree(crypto_temp, ignore_errors=True)
        if started_stack:
            cli(["stop"], check=False)


if __name__ == "__main__":
    main()
