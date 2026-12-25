#!/usr/bin/env python3
"""Disposable PostgreSQL/PostgREST/core evidence for Sentinel managed control.

This harness uses no production project and no device execution path. It proves
that the real Rust core reaches the real migrated RPC surface through HTTP and
PostgREST JWT/RLS, including foreign-asset non-enumeration.
"""
import base64
import hashlib
import hmac
import json
import os
from pathlib import Path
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
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from datetime import datetime, timedelta, timezone

from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from cryptography.hazmat.primitives.asymmetric.mldsa import MLDSA65PrivateKey
from cryptography.hazmat.primitives.serialization import Encoding, PublicFormat

ROOT = Path(__file__).resolve().parents[4]
TESTS = Path(__file__).resolve().parent
sys.path.insert(0, str(ROOT / "tool"))
from sentinel_agent_lab import DeviceKey, Journal, write_private_atomic  # noqa: E402
import sentinel_dispatch_lab  # noqa: E402
import sentinel_renewal_lab  # noqa: E402
import sentinel_renewal_service_lab  # noqa: E402
import sentinel_enrollment_status_lab  # noqa: E402
PG = "dutiva-sentinel-live-pg"
REST = "dutiva-sentinel-live-rest"
JWT_SECRET = "disposable-sentinel-live-secret-32b"
USER = "00000000-0000-0000-0000-000000000001"
FOREIGN_ASSET = "00000000-0000-0000-0000-0000000000a0"
ENROLLMENT = "00000000-0000-0000-0000-0000000000e1"
GRANT = "00000000-0000-0000-0000-0000000000b1"
PLAN_APPROVED = "00000000-0000-0000-0000-0000000000c1"
PLAN_PENDING = "00000000-0000-0000-0000-0000000000c2"
APPROVAL = "00000000-0000-0000-0000-0000000000d1"
FOREIGN_USER = "00000000-0000-0000-0000-000000000009"
ROLLBACK_ASSET = "00000000-0000-0000-0000-0000000000b2"
ROLLBACK_ENROLLMENT = "00000000-0000-0000-0000-0000000000e2"
ROLLBACK_GRANT = "00000000-0000-0000-0000-0000000000b3"
ROLLBACK_PLAN = "00000000-0000-0000-0000-0000000000c3"
ROLLBACK_APPROVAL = "00000000-0000-0000-0000-0000000000d2"
ROLLBACK_COMMAND = "00000000-0000-0000-0000-0000000000c4"
CANCEL_GRANT = "00000000-0000-0000-0000-0000000000b4"
CANCEL_PLAN = "00000000-0000-0000-0000-0000000000c5"
CANCEL_APPROVAL = "00000000-0000-0000-0000-0000000000d3"
CANCEL_COMMAND = "00000000-0000-0000-0000-0000000000c6"
PROGRESS_GRANT = "00000000-0000-0000-0000-0000000000b5"
PROGRESS_PLAN = "00000000-0000-0000-0000-0000000000c7"
PROGRESS_APPROVAL = "00000000-0000-0000-0000-0000000000d4"
PROGRESS_COMMAND = "00000000-0000-0000-0000-0000000000c8"
PROGRESS_UNKNOWN_RECEIPT = "00000000-0000-0000-0000-0000000000e4"
PROGRESS_FINAL_RECEIPT = "00000000-0000-0000-0000-0000000000e5"
ROLLBACK_RECEIPT = "00000000-0000-0000-0000-0000000000e3"
DISPATCH_SECRET = "disposable-dispatch-secret"
EXECUTION_SECRET = "disposable-execution-secret"


def free_port():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


REST_PORT = free_port()
PROXY_PORT = free_port()
DISPATCH_PORT = free_port()
RECEIPT_PORT = free_port()
EXECUTION_PORT = free_port()
RENEWAL_PORT = free_port()
STATUS_PORT = free_port()
DENO = Path(shutil.which("deno") or "/home/ubuntu/toolchain/deno/deno")


class SupabaseShapeProxy(BaseHTTPRequestHandler):
    """Test-only `/rest/v1` adapter in front of bare PostgREST."""

    rest_paths = []

    def do_GET(self):
        if self.path.startswith("/auth/v1/user"):
            token = (self.headers.get("authorization") or "").removeprefix("Bearer ")
            if token != member_jwt():
                payload = json.dumps({"message": "invalid JWT"}).encode()
                self.send_response(401)
            else:
                payload = json.dumps({
                    "id": USER,
                    "aud": "authenticated",
                    "role": "authenticated",
                    "email": "sentinel-live@example.test",
                }).encode()
                self.send_response(200)
            self.send_header("content-type", "application/json")
            self.send_header("content-length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)
            return
        self.forward()

    def forward(self):
        if self.path.startswith("/rest/v1/organizations?"):
            type(self).rest_paths.append(self.path)
        length = int(self.headers.get("content-length") or "0")
        body = self.rfile.read(length) if length else None
        path = self.path
        if path.startswith("/rest/v1"):
            path = path[len("/rest/v1"):] or "/"
        req = urllib.request.Request(
            f"http://127.0.0.1:{REST_PORT}{path}", data=body, method=self.command,
        )
        for name, value in self.headers.items():
            if name.lower() not in {"host", "content-length", "connection"}:
                req.add_header(name, value)
        try:
            with urllib.request.urlopen(req, timeout=15) as upstream:
                payload = upstream.read()
                status = upstream.status
                headers = upstream.headers.items()
        except urllib.error.HTTPError as upstream:
            payload = upstream.read()
            status = upstream.code
            headers = upstream.headers.items()
        self.send_response(status)
        for name, value in headers:
            if name.lower() not in {"connection", "transfer-encoding", "content-length"}:
                self.send_header(name, value)
        self.send_header("content-length", str(len(payload)))
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(payload)

    def do_POST(self):
        self.forward()

    def do_PATCH(self):
        self.forward()

    def do_DELETE(self):
        self.forward()

    def do_HEAD(self):
        self.forward()

    def log_message(self, *_args):
        return


def jwt_part(value):
    raw = json.dumps(value, separators=(",", ":")).encode()
    return base64.urlsafe_b64encode(raw).rstrip(b"=")


def jwt(role, sub=None):
    header = jwt_part({"alg": "HS256", "typ": "JWT"})
    payload_data = {"role": role, "iat": 1766000000, "exp": 1899000000}
    if sub:
        payload_data["sub"] = sub
    payload = jwt_part(payload_data)
    sig = hmac.new(JWT_SECRET.encode(), header + b"." + payload, hashlib.sha256).digest()
    return (header + b"." + payload + b"." + base64.urlsafe_b64encode(sig).rstrip(b"=")).decode()


def member_jwt():
    return jwt("authenticated", USER)


def firewall_payload(service, management, operation="loopback_service_drop"):
    return (
        "DUTIVA-SENTINEL-HOST-FIREWALL-V1\n"
        f"{operation}\n"
        f"service_port={service}\n"
        f"management_port={management}\n"
    ).encode()


def rpc(name, payload, token):
    req = urllib.request.Request(
        f"http://127.0.0.1:{REST_PORT}/rpc/{name}",
        data=json.dumps(payload, separators=(",", ":")).encode(),
        method="POST",
        headers={
            "authorization": f"Bearer {token}",
            "apikey": "disposable-anon-key",
            "content-type": "application/json",
        },
    )
    with urllib.request.urlopen(req, timeout=15) as response:
        return json.loads(response.read())


def run(args, **kwargs):
    return subprocess.run(args, check=True, text=True, **kwargs)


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



class HybridSigner:
    """ADR-0039 composite Ed25519 + ML-DSA-65 release-signer fixture."""

    def __init__(self):
        self.ed = Ed25519PrivateKey.generate()
        self.ml = MLDSA65PrivateKey.generate()
        self.public_hex = (
            self.ed.public_key().public_bytes(Encoding.Raw, PublicFormat.Raw)
            + self.ml.public_key().public_bytes_raw()
        ).hex()

    def sign_hex(self, canonical):
        return (self.ed.sign(canonical) + self.ml.sign(canonical)).hex()

def canonical_command(envelope):
    order = (
        "key_id", "command_id", "tenant_id", "asset_id", "enrollment_id",
        "actor_id", "grant_id", "approval_id", "capability", "policy_version",
        "parameters_sha256", "issued_at", "expires_at",
    )
    return (
        "DUTIVA-SENTINEL-COMMAND-V2\n"
        + "\n".join(envelope[field] for field in order) + "\n"
    ).encode("ascii")


def admit_signed_command(org, plan, command, asset, enrollment, grant, approval,
                         capability, policy_version, parameters_digest, signer_key_id,
                         signer_private, signer_fingerprint, issued, expires):
    envelope = {
        "key_id": signer_key_id,
        "command_id": command,
        "tenant_id": org,
        "asset_id": asset,
        "enrollment_id": enrollment,
        "actor_id": USER,
        "grant_id": grant,
        "approval_id": approval,
        "capability": capability,
        "policy_version": str(policy_version),
        "parameters_sha256": parameters_digest,
        "issued_at": str(issued),
        "expires_at": str(expires),
    }
    canonical = canonical_command(envelope)
    command_digest = hashlib.sha256(canonical).hexdigest()
    signature = signer_private.sign_hex(canonical)
    admitted = rpc("sentinel_managed_admit_command", {
        "p_org": org,
        "p_plan": plan,
        "p_command": command,
        "p_asset": asset,
        "p_enrollment": enrollment,
        "p_actor": USER,
        "p_grant": grant,
        "p_approval": approval,
        "p_capability": capability,
        "p_policy_version": policy_version,
        "p_parameters_digest": parameters_digest,
        "p_signer_key_id": signer_key_id,
        "p_nonce": command_digest,
        "p_command_digest": command_digest,
        "p_signature_hex": signature,
        "p_signer_key_fingerprint": signer_fingerprint,
        "p_issued_at": postgres_time(issued),
        "p_expires_at": postgres_time(expires),
    }, jwt("sentinel_command_verifier"))
    assert admitted == command, admitted
    return envelope, signature, command_digest


def postgres_time(seconds):
    return datetime.fromtimestamp(seconds, timezone.utc).isoformat()


def copy_edge_functions(tmpdir):
    source = ROOT / "backends" / "sentinel" / "supabase" / "functions"
    target = tmpdir / "functions"
    shutil.copytree(source / "_shared", target / "_shared")
    for name, port in (
        ("sentinel-managed-dispatch", DISPATCH_PORT),
        ("sentinel-managed-receipt", RECEIPT_PORT),
        ("sentinel-managed-execution-precheck", EXECUTION_PORT),
        ("sentinel-managed-enrollment-renewal", RENEWAL_PORT),
        ("sentinel-managed-enrollment-status", STATUS_PORT),
    ):
        shutil.copytree(source / name, target / name)
        index = target / name / "index.ts"
        index.write_text(index.read_text().replace(
            "Deno.serve(async (req)",
            f"Deno.serve({{ hostname: '127.0.0.1', port: {port} }}, async (req)",
            1,
        ))
    return target


def start_edge_function(directory, name, log, extra_env):
    env = os.environ.copy()
    env.update({
        "SUPABASE_REST_URL": f"http://127.0.0.1:{REST_PORT}",
    })
    env.update(extra_env)
    handle = open(log, "wb")
    return subprocess.Popen(
        [str(DENO), "run", "--allow-all", "index.ts"],
        cwd=directory / name,
        env=env,
        stdout=handle,
        stderr=subprocess.STDOUT,
    )


def start_dispatch_function(directory, log):
    return start_edge_function(directory, "sentinel-managed-dispatch", log, {
        "SENTINEL_DISPATCHER_JWT": jwt("sentinel_dispatcher"),
        "SENTINEL_DISPATCH_SECRET": DISPATCH_SECRET,
        "SENTINEL_DISPATCH_RATE_LIMIT_PER_MINUTE": "20",
    })


def start_receipt_function(directory, log):
    return start_edge_function(directory, "sentinel-managed-receipt", log, {
        "SENTINEL_RECEIPT_VERIFIER_JWT": jwt("sentinel_receipt_verifier"),
        "SENTINEL_RECEIPT_RATE_LIMIT_PER_MINUTE": "20",
    })


def start_execution_function(directory, log):
    return start_edge_function(directory, "sentinel-managed-execution-precheck", log, {
        "SENTINEL_EXECUTION_VERIFIER_JWT": jwt("sentinel_execution_verifier"),
        "SENTINEL_EXECUTION_SECRET": EXECUTION_SECRET,
        "SENTINEL_EXECUTION_RATE_LIMIT_PER_MINUTE": "20",
    })


def start_renewal_function(directory, log):
    return start_edge_function(directory, "sentinel-managed-enrollment-renewal", log, {
        "SENTINEL_ENROLLMENT_VERIFIER_JWT": jwt("sentinel_enrollment_verifier"),
        "SENTINEL_ENROLLMENT_RATE_LIMIT_PER_MINUTE": "20",
    })


def start_status_function(directory, log):
    return start_edge_function(directory, "sentinel-managed-enrollment-status", log, {
        "SENTINEL_ENROLLMENT_VERIFIER_JWT": jwt("sentinel_enrollment_verifier"),
        "SENTINEL_ENROLLMENT_RATE_LIMIT_PER_MINUTE": "20",
    })


def post_json(url, payload, secret=None):
    headers = {"content-type": "application/json"}
    if secret is not None:
        headers["x-sentinel-dispatch-secret"] = secret
    request = urllib.request.Request(
        url,
        data=json.dumps(payload, separators=(",", ":")).encode(),
        method="POST",
        headers=headers,
    )
    opener = urllib.request.build_opener(sentinel_dispatch_lab.NoRedirect())
    try:
        with opener.open(request, timeout=10) as response:
            raw = response.read(8192)
            status = response.status
    except urllib.error.HTTPError as error:
        raw = error.read(8192)
        status = error.code
    try:
        body = json.loads(raw.decode())
    except (UnicodeDecodeError, json.JSONDecodeError):
        body = None
    return status, body


def wait_port(port, label, process, log):
    for _ in range(100):
        if process.poll() is not None:
            raise RuntimeError(f"{label} exited early\n{Path(log).read_text(errors='replace')}")
        try:
            with socket.create_connection(("127.0.0.1", port), timeout=0.2):
                return
        except OSError:
            time.sleep(0.1)
    raise RuntimeError(f"{label} did not listen\n{Path(log).read_text(errors='replace')}")


def cargo_test(test_name, env):
    cargo = shutil.which("cargo") or "/home/ubuntu/.cargo/bin/cargo"
    result = subprocess.run([
        cargo, "test", "-q", "-p", "dutiva-core", "--no-default-features", "--features", "sentinel",
        test_name, "--", "--ignored", "--nocapture",
    ], cwd=ROOT, env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if result.returncode != 0:
        raise RuntimeError(f"{test_name} failed\n{result.stdout}")
    return result.stdout


def main():
    subprocess.run(["docker", "rm", "-f", PG], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    subprocess.run(["docker", "rm", "-f", REST], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    proxy = None
    edge_processes = []
    tempdir = Path(tempfile.mkdtemp(prefix="sentinel-live-core-"))
    try:
        docker("run", "--rm", "-d", "--name", PG, "-e", "POSTGRES_PASSWORD=test",
               "-p", "127.0.0.1::5432", "postgres:18", stdout=subprocess.DEVNULL)
        port_line = subprocess.check_output(["docker", "port", PG, "5432/tcp"], text=True).strip().splitlines()[0]
        pg_port = int(port_line.rsplit(":", 1)[1])
        env = os.environ.copy()
        env["PGPASSWORD"] = "test"
        subprocess.run(
            [
                "bash",
                str(ROOT / "tool" / "wait_postgres.sh"),
                "127.0.0.1",
                str(pg_port),
                "postgres",
                "postgres",
            ],
            check=True,
            env=env,
        )
        run([
            "psql", "-X", "-v", "ON_ERROR_STOP=1", "-h", "127.0.0.1", "-p", str(pg_port),
            "-U", "postgres", "-d", "postgres", "-f", str(TESTS / "sentinel_live_fixture.sql"),
        ], cwd=TESTS, env=env, stdout=subprocess.DEVNULL)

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
            "-e", "PGRST_SERVER_HOST=127.0.0.1",
            "postgrest/postgrest:v14.1",
            stdout=subprocess.DEVNULL,
        )
        for _ in range(60):
            try:
                urllib.request.urlopen(f"http://127.0.0.1:{REST_PORT}/", timeout=1).close()
                break
            except urllib.error.HTTPError:
                break
            except Exception:
                time.sleep(0.5)
        else:
            logs = subprocess.run(["docker", "logs", REST], text=True, stdout=subprocess.PIPE,
                                  stderr=subprocess.STDOUT).stdout
            raise RuntimeError(f"PostgREST did not become ready\n{logs}")

        proxy = ThreadingHTTPServer(("127.0.0.1", PROXY_PORT), SupabaseShapeProxy)
        threading.Thread(target=proxy.serve_forever, daemon=True).start()
        test_env = os.environ.copy()
        test_env.update({
            "SENTINEL_LIVE_API_URL": f"http://127.0.0.1:{PROXY_PORT}",
            "SENTINEL_LIVE_ANON_KEY": "disposable-anon-key",
            "SENTINEL_LIVE_ACCESS_TOKEN": member_jwt(),
            "SENTINEL_LIVE_USER_ID": USER,
            "SENTINEL_LIVE_DB": str(tempdir / "sentinel-live.db"),
            "SENTINEL_LIVE_FOREIGN_ASSET": FOREIGN_ASSET,
        })
        first = cargo_test("sentinel_live_managed_invitation_round_trip", test_env)
        print(first, end="")
        if "SENTINEL_LIVE_INVITATION_PASSED" not in first:
            raise RuntimeError("first live core completion marker absent")
        values = dict(
            line.split("=", 1) for line in first.splitlines()
            if line.startswith("SENTINEL_LIVE_") and "=" in line
        )
        org = values["SENTINEL_LIVE_ORG"]
        asset = values["SENTINEL_LIVE_ASSET"]
        psql(pg_port, f"""
          insert into public.sentinel_managed_enrollments
            (id,organization_id,asset_id,key_fingerprint,public_key_hex,enrolled_by,created_at,expires_at)
          values ('{ENROLLMENT}','{org}','{asset}',
            encode(extensions.digest(decode(repeat('f',64),'hex'),'sha256'),'hex'),repeat('f',64),
            '{USER}',now()-interval '1 day',now()+interval '29 days');
        """)
        approved_payload = firewall_payload(43101, 43102)
        pending_payload = firewall_payload(43111, 43112)
        approved_hex = approved_payload.hex()
        pending_hex = pending_payload.hex()
        approved_digest = hashlib.sha256(approved_payload).hexdigest()
        pending_digest = hashlib.sha256(pending_payload).hexdigest()
        psql(pg_port, f"""
          insert into public.sentinel_managed_grants
            (id,organization_id,asset_id,enrollment_id,actor_id,granted_by,
             capability,policy_version,created_at,expires_at)
          values ('{GRANT}','{org}','{asset}','{ENROLLMENT}','{USER}','{USER}',
            'host_firewall',1,now()-interval '3 minutes',now()+interval '30 minutes');
          insert into public.sentinel_managed_plans
            (id,organization_id,asset_id,enrollment_id,grant_id,actor_id,
             capability,policy_version,parameters,parameters_digest,created_at,expires_at)
          values
            ('{PLAN_APPROVED}','{org}','{asset}','{ENROLLMENT}','{GRANT}','{USER}',
             'host_firewall',1,decode('{approved_hex}','hex'),'{approved_digest}',
             now()-interval '2 minutes',now()+interval '20 minutes'),
            ('{PLAN_PENDING}','{org}','{asset}','{ENROLLMENT}','{GRANT}','{USER}',
             'host_firewall',1,decode('{pending_hex}','hex'),'{pending_digest}',
             now()-interval '1 minute',now()+interval '19 minutes');
          insert into public.sentinel_managed_approvals
            (id,organization_id,asset_id,enrollment_id,plan_id,approved_by,created_at,expires_at)
          values ('{APPROVAL}','{org}','{asset}','{ENROLLMENT}','{PLAN_APPROVED}',
            '{USER}',now()-interval '90 seconds',now()+interval '10 minutes');
          insert into public.sentinel_managed_review_reservations
            (organization_id,plan_id,actor_id,parameters_digest,reserved_at)
          values ('{org}','{PLAN_APPROVED}','{USER}','{approved_digest}',now()-interval '80 seconds');
        """)
        test_env["SENTINEL_LIVE_ASSET"] = asset
        test_env["SENTINEL_LIVE_ENROLLMENT"] = ENROLLMENT
        audit_export_path = tempdir / "sentinel-managed-audit-export.json"
        test_env["SENTINEL_LIVE_AUDIT_EXPORT"] = str(audit_export_path)
        plan_page = cargo_test("sentinel_live_managed_plan_page", test_env)
        print(plan_page, end="")
        if "SENTINEL_LIVE_PLAN_PAGE_CORE_PASSED" not in plan_page:
            raise RuntimeError("managed-plan live core completion marker absent")
        pause = cargo_test("sentinel_live_managed_execution_pause", test_env)
        print(pause, end="")
        if "SENTINEL_LIVE_EXECUTION_PAUSE_PASSED" not in pause:
            raise RuntimeError("execution-pause live core completion marker absent")
        pause_outcomes = psql_scalar(pg_port, f"""
          select string_agg(outcome,'>' order by sequence)
          from public.sentinel_managed_audit_events
          where organization_id='{org}' and action='set_execution_paused'
        """)
        assert pause_outcomes == "paused>already_paused>resumed>already_resumed", (
            pause_outcomes, pause,
        )
        foreign_pause_status = rpc("sentinel_managed_execution_status", {
            "p_org": org,
        }, jwt("authenticated", FOREIGN_USER))
        assert foreign_pause_status is None, foreign_pause_status
        print("SENTINEL LIVE MANAGED EXECUTION PAUSE PASSED")

        print("drill: authenticated dispatcher transport rollback", flush=True)
        agent_dir = tempdir / "agent"
        agent_dir.mkdir(mode=0o700)
        agent_dir.chmod(0o700)
        device_key = DeviceKey.load_or_create(agent_dir)
        enrolled_through = (
            datetime.now(timezone.utc).replace(microsecond=0) + timedelta(days=1)
        ).isoformat().replace("+00:00", "Z")
        DeviceKey.record_enrollment_schedule(agent_dir, org, ROLLBACK_ASSET, {
            "status": "enrolled",
            "enrollment_id": ROLLBACK_ENROLLMENT,
            "enrolled_through": enrolled_through,
        })
        signer_private = HybridSigner()
        signer_public = signer_private.public_hex
        signer_fingerprint = hashlib.sha256(bytes.fromhex(signer_public)).hexdigest()
        signer_key_id = "live-release-signer"
        DeviceKey.record_signer_trust(
            agent_dir, org, signer_key_id, signer_public, signer_fingerprint)
        rollback_payload = firewall_payload(
            46511, 46512, operation="loopback_service_drop_rollback")
        rollback_hex = rollback_payload.hex()
        rollback_digest = hashlib.sha256(rollback_payload).hexdigest()
        progress_payload = firewall_payload(46521, 46522)
        progress_hex = progress_payload.hex()
        progress_digest = hashlib.sha256(progress_payload).hexdigest()
        psql(pg_port, f"""
          insert into public.sentinel_assets (id,organization_id,kind,identifier,created_by)
          values ('{ROLLBACK_ASSET}','{org}','host','198.51.100.95','{USER}');
          insert into public.sentinel_managed_enrollments
            (id,organization_id,asset_id,key_fingerprint,public_key_hex,enrolled_by,created_at,expires_at)
          values ('{ROLLBACK_ENROLLMENT}','{org}','{ROLLBACK_ASSET}',
            '{device_key.key_fingerprint}','{device_key.public_key_hex}',
            '{USER}',now()-interval '1 minute',now()+interval '1 day');
          insert into public.sentinel_managed_signer_keys
            (organization_id,key_id,public_key_hex,key_fingerprint)
          values ('{org}','{signer_key_id}','{signer_public}','{signer_fingerprint}');
          insert into public.sentinel_managed_grants
            (id,organization_id,asset_id,enrollment_id,actor_id,granted_by,
             capability,policy_version,created_at,expires_at)
          values ('{ROLLBACK_GRANT}','{org}','{ROLLBACK_ASSET}','{ROLLBACK_ENROLLMENT}',
            '{USER}','{USER}','host_firewall',2,now()-interval '1 minute',now()+interval '30 minutes');
          insert into public.sentinel_managed_plans
            (id,organization_id,asset_id,enrollment_id,grant_id,actor_id,
             capability,policy_version,parameters,parameters_digest,created_at,expires_at)
          values ('{ROLLBACK_PLAN}','{org}','{ROLLBACK_ASSET}','{ROLLBACK_ENROLLMENT}',
            '{ROLLBACK_GRANT}','{USER}','host_firewall',2,decode('{rollback_hex}','hex'),
            '{rollback_digest}',now()-interval '50 seconds',now()+interval '20 minutes');
          insert into public.sentinel_managed_approvals
            (id,organization_id,asset_id,enrollment_id,plan_id,approved_by,created_at,expires_at)
          values ('{ROLLBACK_APPROVAL}','{org}','{ROLLBACK_ASSET}','{ROLLBACK_ENROLLMENT}',
            '{ROLLBACK_PLAN}','{USER}',now()-interval '40 seconds',now()+interval '10 minutes');
          insert into public.sentinel_managed_review_reservations
            (organization_id,plan_id,actor_id,parameters_digest,reserved_at)
          values ('{org}','{ROLLBACK_PLAN}','{USER}','{rollback_digest}',now()-interval '30 seconds');
          insert into public.sentinel_managed_grants
            (id,organization_id,asset_id,enrollment_id,actor_id,granted_by,
             capability,policy_version,created_at,expires_at)
          values ('{CANCEL_GRANT}','{org}','{ROLLBACK_ASSET}','{ROLLBACK_ENROLLMENT}',
            '{USER}','{USER}','host_firewall',2,now()-interval '1 minute',now()+interval '30 minutes');
          insert into public.sentinel_managed_plans
            (id,organization_id,asset_id,enrollment_id,grant_id,actor_id,
             capability,policy_version,parameters,parameters_digest,created_at,expires_at)
          values ('{CANCEL_PLAN}','{org}','{ROLLBACK_ASSET}','{ROLLBACK_ENROLLMENT}',
            '{CANCEL_GRANT}','{USER}','host_firewall',2,decode('{rollback_hex}','hex'),
            '{rollback_digest}',now()-interval '50 seconds',now()+interval '20 minutes');
          insert into public.sentinel_managed_approvals
            (id,organization_id,asset_id,enrollment_id,plan_id,approved_by,created_at,expires_at)
          values ('{CANCEL_APPROVAL}','{org}','{ROLLBACK_ASSET}','{ROLLBACK_ENROLLMENT}',
            '{CANCEL_PLAN}','{USER}',now()-interval '40 seconds',now()+interval '10 minutes');
          insert into public.sentinel_managed_review_reservations
            (organization_id,plan_id,actor_id,parameters_digest,reserved_at)
          values ('{org}','{CANCEL_PLAN}','{USER}','{rollback_digest}',now()-interval '30 seconds');
          insert into public.sentinel_managed_grants
            (id,organization_id,asset_id,enrollment_id,actor_id,granted_by,
             capability,policy_version,created_at,expires_at)
          values ('{PROGRESS_GRANT}','{org}','{ROLLBACK_ASSET}','{ROLLBACK_ENROLLMENT}',
            '{USER}','{USER}','host_firewall',1,now()-interval '1 minute',now()+interval '30 minutes');
          insert into public.sentinel_managed_plans
            (id,organization_id,asset_id,enrollment_id,grant_id,actor_id,
             capability,policy_version,parameters,parameters_digest,created_at,expires_at)
          values ('{PROGRESS_PLAN}','{org}','{ROLLBACK_ASSET}','{ROLLBACK_ENROLLMENT}',
            '{PROGRESS_GRANT}','{USER}','host_firewall',1,decode('{progress_hex}','hex'),
            '{progress_digest}',now()-interval '50 seconds',now()+interval '20 minutes');
          insert into public.sentinel_managed_approvals
            (id,organization_id,asset_id,enrollment_id,plan_id,approved_by,created_at,expires_at)
          values ('{PROGRESS_APPROVAL}','{org}','{ROLLBACK_ASSET}','{ROLLBACK_ENROLLMENT}',
            '{PROGRESS_PLAN}','{USER}',now()-interval '40 seconds',now()+interval '10 minutes');
          insert into public.sentinel_managed_review_reservations
            (organization_id,plan_id,actor_id,parameters_digest,reserved_at)
          values ('{org}','{PROGRESS_PLAN}','{USER}','{progress_digest}',now()-interval '30 seconds');
        """)
        issued = int(time.time()) - 1
        expires = issued + 240
        envelope, signature, command_digest = admit_signed_command(
            org, ROLLBACK_PLAN, ROLLBACK_COMMAND, ROLLBACK_ASSET, ROLLBACK_ENROLLMENT,
            ROLLBACK_GRANT, ROLLBACK_APPROVAL, "host_firewall", 2, rollback_digest,
            signer_key_id, signer_private, signer_fingerprint, issued, expires)
        cancel_envelope, cancel_signature, cancel_digest = admit_signed_command(
            org, CANCEL_PLAN, CANCEL_COMMAND, ROLLBACK_ASSET, ROLLBACK_ENROLLMENT,
            CANCEL_GRANT, CANCEL_APPROVAL, "host_firewall", 2, rollback_digest,
            signer_key_id, signer_private, signer_fingerprint, issued, expires)
        progress_envelope, progress_signature, progress_digest_signed = admit_signed_command(
            org, PROGRESS_PLAN, PROGRESS_COMMAND, ROLLBACK_ASSET, ROLLBACK_ENROLLMENT,
            PROGRESS_GRANT, PROGRESS_APPROVAL, "host_firewall", 1, progress_digest,
            signer_key_id, signer_private, signer_fingerprint, issued, expires)

        functions = copy_edge_functions(tempdir)
        dispatch_log = tempdir / "managed-dispatch.log"
        dispatch_process = start_dispatch_function(functions, dispatch_log)
        edge_processes.append(dispatch_process)
        wait_port(DISPATCH_PORT, "sentinel-managed-dispatch", dispatch_process, dispatch_log)
        receipt_log = tempdir / "managed-receipt.log"
        receipt_process = start_receipt_function(functions, receipt_log)
        edge_processes.append(receipt_process)
        wait_port(RECEIPT_PORT, "sentinel-managed-receipt", receipt_process, receipt_log)
        execution_log = tempdir / "managed-execution-precheck.log"
        execution_process = start_execution_function(functions, execution_log)
        edge_processes.append(execution_process)
        wait_port(
            EXECUTION_PORT, "sentinel-managed-execution-precheck", execution_process, execution_log)
        dispatch_url = f"http://127.0.0.1:{DISPATCH_PORT}/"
        receipt_url = f"http://127.0.0.1:{RECEIPT_PORT}/"
        execution_url = f"http://127.0.0.1:{EXECUTION_PORT}/"
        renewal_log = tempdir / "managed-enrollment-renewal.log"
        renewal_process = start_renewal_function(functions, renewal_log)
        edge_processes.append(renewal_process)
        wait_port(
            RENEWAL_PORT, "sentinel-managed-enrollment-renewal", renewal_process, renewal_log)
        renewal_url = f"http://127.0.0.1:{RENEWAL_PORT}/"
        status_log = tempdir / "managed-enrollment-status.log"
        status_process = start_status_function(functions, status_log)
        edge_processes.append(status_process)
        wait_port(
            STATUS_PORT, "sentinel-managed-enrollment-status", status_process, status_log)
        status_url = f"http://127.0.0.1:{STATUS_PORT}/"

        renewal_now = int(time.time())
        dropped_renewal_outcomes = []
        submitted_renewal_proofs = []
        first_pending_renewal_ids = []

        def dropping_then_real_renewal_transport(proof):
            submitted_renewal_proofs.append(proof)
            outcome = sentinel_renewal_lab.submit_renewal_proof(renewal_url, proof)
            if outcome is None:
                status, body = post_json(renewal_url, proof)
                raise AssertionError(
                    f"renewal endpoint did not accept an exact proof: {status} {body}")
            if not dropped_renewal_outcomes:
                dropped_renewal_outcomes.append(outcome)
                pending = DeviceKey.pending_renewal_proof(agent_dir)
                assert pending is not None
                first_pending_renewal_ids.append(pending["envelope"]["renewal_id"])
                return None
            return outcome

        submitted_status_proofs = []

        def service_status_transport(proof):
            submitted_status_proofs.append(proof)
            outcome = sentinel_enrollment_status_lab.submit_enrollment_status_proof(
                status_url, proof)
            if outcome is None:
                status, body = post_json(status_url, proof)
                raise AssertionError(
                    f"status endpoint did not accept the service proof: {status} {body}")
            return outcome

        service_now = [renewal_now]
        renewal_service_sleeps = []

        def renewal_service_clock():
            return service_now[0]

        def renewal_service_sleep(seconds):
            renewal_service_sleeps.append(seconds)
            service_now[0] += seconds

        renewal_service = sentinel_renewal_service_lab.run_renewal_service(
            agent_dir,
            dropping_then_real_renewal_transport,
            renewal_service_clock,
            renewal_service_sleep,
            2 * 24 * 60 * 60,
            {
                "idle_max_seconds": 60,
                "retry_initial_seconds": 1,
                "retry_max_seconds": 2,
                "jitter_basis_points": 0,
            },
            random_fraction=lambda: 0,
            max_iterations=2,
            status_submit=service_status_transport,
            status_timing={"initial_seconds": 0, "interval_seconds": 60},
        )
        assert renewal_service["status"] == "iteration_limit", renewal_service
        assert renewal_service["iterations"] == 2, renewal_service
        assert renewal_service["status_polls"] == 1, renewal_service
        service_status = renewal_service["last_enrollment_status"]
        assert service_status["status"] == "enrollment_status", renewal_service
        assert service_status["enrollment_state"] == "active", renewal_service
        assert service_status["organization_state"] == "active", renewal_service
        assert service_status["asset_state"] == "active", renewal_service
        assert len(submitted_status_proofs) == 1, submitted_status_proofs
        assert renewal_service_sleeps == [1], renewal_service
        assert len(submitted_renewal_proofs) == 2, submitted_renewal_proofs
        assert submitted_renewal_proofs[0] == submitted_renewal_proofs[1]
        second_renewal = renewal_service["last"]
        assert second_renewal["status"] == "renewed", renewal_service
        assert len(first_pending_renewal_ids) == 1
        renewal_id = first_pending_renewal_ids[0]
        assert second_renewal["renewal_id"] == renewal_id, second_renewal
        assert second_renewal["renewed_through"] == dropped_renewal_outcomes[0]["renewed_through"], (
            second_renewal, dropped_renewal_outcomes,
        )
        renewal_rows = psql_scalar(pg_port, f"""
          select count(*) from public.sentinel_managed_enrollment_renewals
          where organization_id='{org}' and asset_id='{ROLLBACK_ASSET}'
            and enrollment_id='{ROLLBACK_ENROLLMENT}'
        """)
        assert renewal_rows == "1", renewal_rows
        settled_renewal = sentinel_renewal_lab.run_renewal_scheduler_step(
            agent_dir,
            lambda _proof: (_ for _ in ()).throw(AssertionError("renewal transport reused")),
            service_now[0] + 1,
            2 * 24 * 60 * 60,
        )
        assert settled_renewal["status"] == "not_due", settled_renewal

        status_now = int(time.time())
        manual_status_id = "00000000-0000-0000-0000-000000000701"
        manual_status_proof = device_key.enrollment_status_proof(
            manual_status_id, org, ROLLBACK_ASSET, ROLLBACK_ENROLLMENT,
            str(status_now), str(status_now + 240),
        )
        manual_status = sentinel_enrollment_status_lab.submit_enrollment_status_proof(
            status_url, manual_status_proof)
        if manual_status is None:
            status, body = post_json(status_url, manual_status_proof)
            raise AssertionError(
                f"status endpoint did not accept the first exact proof: {status} {body}")
        assert manual_status["status"] == "enrollment_status", manual_status
        assert manual_status["status_id"] == manual_status_id, manual_status
        assert manual_status["enrollment_state"] == "active", manual_status
        assert manual_status["organization_state"] == "active", manual_status
        assert manual_status["asset_state"] == "active", manual_status
        assert manual_status["enrolled_through"] == second_renewal["renewed_through"], (
            manual_status, second_renewal,
        )
        replayed_status = sentinel_enrollment_status_lab.submit_enrollment_status_proof(
            status_url, manual_status_proof)
        assert replayed_status is None, replayed_status
        polled_status_id = "00000000-0000-0000-0000-000000000702"
        polled_status = sentinel_enrollment_status_lab.run_enrollment_status_poll(
            agent_dir,
            lambda proof: sentinel_enrollment_status_lab.submit_enrollment_status_proof(
                status_url, proof),
            int(time.time()),
            status_id_factory=lambda: polled_status_id,
        )
        assert polled_status["status"] == "enrollment_status", polled_status
        assert polled_status["status_id"] == polled_status_id, polled_status
        assert polled_status["enrollment_state"] == "active", polled_status
        status_rows = psql_scalar(pg_port, f"""
          select count(*) from public.sentinel_managed_enrollment_status_challenges
          where organization_id='{org}' and asset_id='{ROLLBACK_ASSET}'
            and enrollment_id='{ROLLBACK_ENROLLMENT}'
        """)
        assert status_rows == "3", status_rows
        print(
            "evidence renewal_service exact_retry=true rows=1 sleeps=1 "
            "status_poll=service_integrated replay_refused=true rows=3 "
            f"renewed_through={second_renewal['renewed_through']}",
            flush=True,
        )

        refused = sentinel_dispatch_lab.fetch_verified_work(
            dispatch_url, "wrong-secret", org, ROLLBACK_COMMAND)
        assert refused is None, refused
        execution_refused = sentinel_dispatch_lab.recheck_execution_authorization(
            execution_url, "wrong-secret", org, ROLLBACK_COMMAND)
        assert execution_refused is False, execution_refused
        execution_audit_before = psql_scalar(pg_port, f"""
          select count(*) from public.sentinel_managed_audit_events
          where organization_id='{org}' and actor_role='sentinel_execution_verifier'
        """)
        assert execution_audit_before == "0", execution_audit_before
        claims_before = psql_scalar(pg_port, f"""
          select count(*) from public.sentinel_managed_dispatch_claims
          where organization_id='{org}' and command_id='{ROLLBACK_COMMAND}'
        """)
        assert claims_before == "0", claims_before
        parent_namespace = os.readlink("/proc/self/ns/net")
        execute_now = int(time.time())

        cancel_work = sentinel_dispatch_lab.fetch_verified_work(
            dispatch_url, DISPATCH_SECRET, org, CANCEL_COMMAND)
        expected_cancel_work = {
            "envelope": cancel_envelope,
            "signature_hex": cancel_signature,
            "parameters_hex": rollback_hex,
            "device_public_key_hex": device_key.public_key_hex,
            "device_key_fingerprint": device_key.key_fingerprint,
            "signer_public_key_hex": signer_public,
            "signer_key_fingerprint": signer_fingerprint,
        }
        assert cancel_work == expected_cancel_work, (cancel_work, expected_cancel_work)
        cancel_claim = psql_scalar(pg_port, f"""
          select count(*) from public.sentinel_managed_dispatch_claims
          where organization_id='{org}' and command_id='{CANCEL_COMMAND}'
        """)
        assert cancel_claim == "1", cancel_claim
        cancelled = rpc("sentinel_managed_cancel_command", {
            "p_org": org,
            "p_command": CANCEL_COMMAND,
        }, member_jwt())
        assert cancelled is True, cancelled
        cancelled_execution_ready = sentinel_dispatch_lab.recheck_execution_authorization(
            execution_url, EXECUTION_SECRET, org, CANCEL_COMMAND)
        assert cancelled_execution_ready is False, cancelled_execution_ready
        cancelled_status, cancelled_body = post_json(dispatch_url, {
            "organization_id": org,
            "command_id": CANCEL_COMMAND,
        }, DISPATCH_SECRET)
        assert cancelled_status == 422, (cancelled_status, cancelled_body)
        assert cancelled_body == {"error": "refused"}, cancelled_body
        cancel_claim_terminal = psql_scalar(pg_port, f"""
          select count(*) from public.sentinel_managed_dispatch_claims
          where organization_id='{org}' and command_id='{CANCEL_COMMAND}'
        """)
        assert cancel_claim_terminal == "1", cancel_claim_terminal
        assert Journal(agent_dir).run_record(CANCEL_COMMAND) is None
        cancellation_rows = psql_scalar(pg_port, f"""
          select count(*) from public.sentinel_managed_command_cancellations
          where organization_id='{org}' and command_id='{CANCEL_COMMAND}'
        """)
        assert cancellation_rows == "1", cancellation_rows

        progress_work = sentinel_dispatch_lab.fetch_verified_work(
            dispatch_url, DISPATCH_SECRET, org, PROGRESS_COMMAND)
        expected_progress_work = {
            "envelope": progress_envelope,
            "signature_hex": progress_signature,
            "parameters_hex": progress_hex,
            "device_public_key_hex": device_key.public_key_hex,
            "device_key_fingerprint": device_key.key_fingerprint,
            "signer_public_key_hex": signer_public,
            "signer_key_fingerprint": signer_fingerprint,
        }
        assert progress_work == expected_progress_work, (progress_work, expected_progress_work)
        progress_work_path = agent_dir / "progress-work.json"
        write_private_atomic(
            progress_work_path, json.dumps(progress_work, separators=(",", ":")).encode())
        progress_stage = tempdir / "progression-stage"
        progress_stage.mkdir(mode=0o700)
        progress_ready = progress_stage / "progression-ready"
        progress_release = progress_stage / "progression-release"
        progression = subprocess.Popen([
            "unshare", "-Urn", sys.executable,
            str(ROOT / "tool" / "sentinel_linux_firewall_lab.py"),
            "--signed-progression-child", parent_namespace, str(agent_dir),
            str(progress_work_path), str(execute_now), str(progress_stage),
        ], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        ready = False
        for _ in range(300):
            if progress_ready.exists():
                ready = True
                break
            if progression.poll() is not None:
                progress_out, progress_err = progression.communicate(timeout=5)
                raise AssertionError(
                    "progression child exited before receipt stage\n"
                    + progress_out + progress_err)
            time.sleep(0.05)
        if not ready:
            progression.kill()
            progress_out, progress_err = progression.communicate(timeout=5)
            raise AssertionError("progression receipt stage timed out\n" + progress_out + progress_err)
        assert Journal(agent_dir).state(PROGRESS_COMMAND) == "unknown"

        progress_receipted_at = str(int(time.time()))
        unknown_proof = DeviceKey.prepare_receipt(
            agent_dir, PROGRESS_UNKNOWN_RECEIPT, org, PROGRESS_COMMAND, ROLLBACK_ASSET,
            ROLLBACK_ENROLLMENT, progress_receipted_at)
        assert unknown_proof is not None
        assert unknown_proof["envelope"]["outcome"] == "unknown", unknown_proof
        expected_unknown_acceptance = {"status": "recorded", "receipt_id": PROGRESS_UNKNOWN_RECEIPT}
        unknown_responses = [
            post_json(receipt_url, unknown_proof),
            post_json(receipt_url, unknown_proof),
        ]
        assert unknown_responses == [
            (200, expected_unknown_acceptance),
            (200, expected_unknown_acceptance),
        ], unknown_responses
        assert DeviceKey.commit_receipt(agent_dir, expected_unknown_acceptance) == PROGRESS_UNKNOWN_RECEIPT
        unknown_rows = psql_scalar(pg_port, f"""
          select count(*) from public.sentinel_managed_command_receipts
          where organization_id='{org}' and command_id='{PROGRESS_COMMAND}'
            and id='{PROGRESS_UNKNOWN_RECEIPT}' and outcome='unknown'
        """)
        assert unknown_rows == "1", unknown_rows
        nonterminal_status, nonterminal_body = post_json(dispatch_url, {
            "organization_id": org,
            "command_id": PROGRESS_COMMAND,
        }, DISPATCH_SECRET)
        assert nonterminal_status == 422, (nonterminal_status, nonterminal_body)
        assert nonterminal_body == {"error": "refused"}, nonterminal_body

        progress_release.write_text("release", encoding="ascii")
        progress_out, progress_err = progression.communicate(timeout=20)
        assert progression.returncode == 0, progress_out + progress_err
        assert progress_out.strip() == "observed", progress_out
        assert Journal(agent_dir).state(PROGRESS_COMMAND) == "observed"
        final_receipted_at = str(int(time.time()))
        final_proof = DeviceKey.prepare_receipt(
            agent_dir, PROGRESS_FINAL_RECEIPT, org, PROGRESS_COMMAND, ROLLBACK_ASSET,
            ROLLBACK_ENROLLMENT, final_receipted_at)
        assert final_proof is not None
        assert final_proof["envelope"]["outcome"] == "succeeded", final_proof
        expected_final_acceptance = {"status": "recorded", "receipt_id": PROGRESS_FINAL_RECEIPT}
        final_status, final_body = post_json(receipt_url, final_proof)
        assert (final_status, final_body) == (200, expected_final_acceptance), (
            final_status, final_body)
        assert DeviceKey.commit_receipt(agent_dir, expected_final_acceptance) == PROGRESS_FINAL_RECEIPT
        progression_outcomes = psql_scalar(pg_port, f"""
          select string_agg(outcome||':'||row_count, ',' order by outcome)
          from (
            select outcome, count(*)::text as row_count
            from public.sentinel_managed_command_receipts
            where organization_id='{org}' and command_id='{PROGRESS_COMMAND}'
            group by outcome
          ) counted
        """)
        assert progression_outcomes == "succeeded:1,unknown:1", progression_outcomes
        terminal_status, terminal_body = post_json(dispatch_url, {
            "organization_id": org,
            "command_id": PROGRESS_COMMAND,
        }, DISPATCH_SECRET)
        assert terminal_status == 422, (terminal_status, terminal_body)
        assert terminal_body == {"error": "refused"}, terminal_body
        progress_claims = psql_scalar(pg_port, f"""
          select count(*) from public.sentinel_managed_dispatch_claims
          where organization_id='{org}' and command_id='{PROGRESS_COMMAND}'
        """)
        assert progress_claims == "1", progress_claims

        work = sentinel_dispatch_lab.fetch_verified_work(
            dispatch_url, DISPATCH_SECRET, org, ROLLBACK_COMMAND)
        expected_work = {
            "envelope": envelope,
            "signature_hex": signature,
            "parameters_hex": rollback_hex,
            "device_public_key_hex": device_key.public_key_hex,
            "device_key_fingerprint": device_key.key_fingerprint,
            "signer_public_key_hex": signer_public,
            "signer_key_fingerprint": signer_fingerprint,
        }
        assert work == expected_work, (work, expected_work)
        exact_retry = sentinel_dispatch_lab.fetch_verified_work(
            dispatch_url, DISPATCH_SECRET, org, ROLLBACK_COMMAND)
        assert exact_retry == work, exact_retry
        claims_after = psql_scalar(pg_port, f"""
          select count(*) from public.sentinel_managed_dispatch_claims
          where organization_id='{org}' and command_id='{ROLLBACK_COMMAND}'
        """)
        assert claims_after == "1", claims_after

        execution_ready = sentinel_dispatch_lab.recheck_execution_authorization(
            execution_url, EXECUTION_SECRET, org, ROLLBACK_COMMAND)
        assert execution_ready is True, execution_ready

        work_path = agent_dir / "rollback-work.json"
        write_private_atomic(work_path, json.dumps(work, separators=(",", ":")).encode())
        executed = subprocess.run([
            "unshare", "-Urn", sys.executable,
            str(ROOT / "tool" / "sentinel_linux_firewall_lab.py"),
            "--signed-rollback-prepared-child", parent_namespace, str(agent_dir),
            str(work_path), str(execute_now),
        ], capture_output=True, text=True, timeout=30)
        assert executed.returncode == 0, executed.stdout + executed.stderr
        assert executed.stdout.strip() == command_digest, executed.stdout
        assert Journal(agent_dir).state(ROLLBACK_COMMAND) == "observed"
        duplicate = subprocess.run([
            "unshare", "-Urn", sys.executable,
            str(ROOT / "tool" / "sentinel_linux_firewall_lab.py"),
            "--signed-work-child", parent_namespace, str(agent_dir),
            str(work_path), str(execute_now),
        ], capture_output=True, text=True, timeout=30)
        assert duplicate.returncode != 0, duplicate.stdout + duplicate.stderr
        assert "exact retry is not execution permission" in duplicate.stderr, duplicate.stderr
        reconciled = DeviceKey.accept_command_work(agent_dir, work, expires + 1)
        assert reconciled["status"] == "exact_retry", reconciled
        assert reconciled["state"] == "observed", reconciled

        receipted_at = str(int(time.time()))
        proof = DeviceKey.prepare_receipt(
            agent_dir, ROLLBACK_RECEIPT, org, ROLLBACK_COMMAND, ROLLBACK_ASSET,
            ROLLBACK_ENROLLMENT, receipted_at)
        assert proof is not None
        assert proof["envelope"]["outcome"] == "succeeded", proof
        prepared_retry = DeviceKey.prepare_receipt(
            agent_dir, ROLLBACK_RECEIPT, org, ROLLBACK_COMMAND, ROLLBACK_ASSET,
            ROLLBACK_ENROLLMENT, receipted_at)
        assert prepared_retry == proof, prepared_retry
        receipt_responses = []
        receipt_errors = []

        def submit_receipt():
            try:
                receipt_responses.append(post_json(receipt_url, proof))
            except Exception as error:  # evidence must name the transport failure
                receipt_errors.append(error)

        submitters = [threading.Thread(target=submit_receipt) for _ in range(2)]
        for submitter in submitters:
            submitter.start()
        for submitter in submitters:
            submitter.join(timeout=10)
        assert not receipt_errors, receipt_errors
        assert len(receipt_responses) == 2, receipt_responses
        expected_acceptance = {"status": "recorded", "receipt_id": ROLLBACK_RECEIPT}
        assert receipt_responses == [(200, expected_acceptance), (200, expected_acceptance)], receipt_responses
        receipt_rows = psql_scalar(pg_port, f"""
          select count(*) from public.sentinel_managed_command_receipts
          where organization_id='{org}' and command_id='{ROLLBACK_COMMAND}'
            and id='{ROLLBACK_RECEIPT}' and outcome='succeeded'
            and device_key_fingerprint='{device_key.key_fingerprint}'
        """)
        assert receipt_rows == "1", receipt_rows
        committed_receipt = DeviceKey.commit_receipt(agent_dir, expected_acceptance)
        assert committed_receipt == ROLLBACK_RECEIPT, committed_receipt
        assert DeviceKey.recover_receipt(agent_dir) == "none"
        redispatch_status, redispatch_body = post_json(dispatch_url, {
            "organization_id": org,
            "command_id": ROLLBACK_COMMAND,
        }, DISPATCH_SECRET)
        assert redispatch_status == 422, (redispatch_status, redispatch_body)
        assert redispatch_body == {"error": "refused"}, redispatch_body
        claims_terminal = psql_scalar(pg_port, f"""
          select count(*) from public.sentinel_managed_dispatch_claims
          where organization_id='{org}' and command_id='{ROLLBACK_COMMAND}'
        """)
        assert claims_terminal == "1", claims_terminal
        execution_audit_count = psql_scalar(pg_port, f"""
          select count(*) from public.sentinel_managed_audit_events
          where organization_id='{org}' and actor_role='sentinel_execution_verifier'
        """)
        assert execution_audit_count == "2", execution_audit_count
        execution_audit_outcomes = psql_scalar(pg_port, f"""
          select string_agg(command_id::text||':'||outcome, ',' order by sequence)
          from public.sentinel_managed_audit_events
          where organization_id='{org}' and actor_role='sentinel_execution_verifier'
            and command_id in ('{CANCEL_COMMAND}','{ROLLBACK_COMMAND}')
        """)
        expected_execution_audit = f"{CANCEL_COMMAND}:refused,{ROLLBACK_COMMAND}:ready"
        assert execution_audit_outcomes == expected_execution_audit, execution_audit_outcomes
        print(
            "evidence dispatch_transport rollback_observed=true exact_claim_rows=1 "
            "execution_recheck=ready/refused duplicate_execution_refused=true "
            "post_claim_cancel_refused=true unknown_to_terminal_receipt=true "
            "receipt_exact_retry_rows=1 redispatch_refused=true",
            flush=True,
        )
        print("SENTINEL LIVE DISPATCH TRANSPORT PASSED")

        second = cargo_test("sentinel_live_managed_enrollment_revocation", test_env)
        print(second, end="")
        if "SENTINEL_LIVE_REVOCATION_PASSED" not in second:
            raise RuntimeError("second live core completion marker absent")
        if "SENTINEL_LIVE_OFFBOARDING_PASSED" not in second:
            raise RuntimeError("offboarding live core completion marker absent")
        if "SENTINEL_LIVE_AUDIT_EXPORT_PASSED" not in second:
            raise RuntimeError("audit-export live core completion marker absent")
        revocations = psql_scalar(pg_port, f"""
          select count(*) from public.sentinel_managed_enrollment_revocations
          where organization_id='{org}' and asset_id='{asset}' and enrollment_id='{ENROLLMENT}'
        """)
        outstanding = psql_scalar(pg_port, f"""
          select count(*) from public.sentinel_managed_invitations
          where organization_id='{org}' and asset_id='{asset}'
            and consumed_at is null and withdrawn_at is null
        """)
        offboardings = psql_scalar(pg_port, f"""
          select count(*) from public.sentinel_managed_asset_offboardings
          where organization_id='{org}' and asset_id='{asset}'
        """)
        archived = psql_scalar(pg_port, f"""
          select archived_at is not null from public.sentinel_assets
          where organization_id='{org}' and id='{asset}'
        """)
        audit = psql_scalar(pg_port, f"""
          select string_agg(outcome,'>' order by sequence)
          from public.sentinel_managed_audit_events
          where organization_id='{org}' and action='offboard_asset'
            and detail->>'target_asset_id'='{asset}'
        """)
        assert revocations == "1", (revocations, second)
        assert outstanding == "0", (outstanding, second)
        assert offboardings == "1", (offboardings, second)
        assert archived == "t", (archived, second)
        assert audit == "offboarded>already_offboarded", (audit, second)
        first_page = rpc("sentinel_managed_plan_page", {
            "p_org": org,
            "p_asset": asset,
            "p_before_created_at_epoch_microseconds": None,
            "p_before_id": None,
            "p_limit": 1,
        }, member_jwt())
        assert len(first_page) == 10, first_page
        assert first_page["read_version"] == 1, first_page
        assert first_page["organization_id"] == org, first_page
        assert first_page["asset_id"] == asset, first_page
        assert first_page["limit"] == 1, first_page
        assert first_page["has_more"] is True, first_page
        assert len(first_page["rows"]) == 1, first_page
        first_row = first_page["rows"][0]
        assert first_row["plan_id"] == PLAN_PENDING, first_page
        assert len(first_row) == 24, first_row
        cursor_epoch = first_page["next_before_created_at_epoch_microseconds"]
        cursor_id = first_page["next_before_id"]
        assert isinstance(cursor_epoch, int) and cursor_epoch > 0, first_page
        assert cursor_id == PLAN_PENDING, first_page
        second_page = rpc("sentinel_managed_plan_page", {
            "p_org": org,
            "p_asset": asset,
            "p_before_created_at_epoch_microseconds": cursor_epoch,
            "p_before_id": cursor_id,
            "p_limit": 1,
        }, member_jwt())
        assert second_page["before_created_at_epoch_microseconds"] == cursor_epoch, second_page
        assert second_page["before_id"] == cursor_id, second_page
        assert second_page["has_more"] is False, second_page
        assert len(second_page["rows"]) == 1, second_page
        second_row = second_page["rows"][0]
        assert second_row["plan_id"] == PLAN_APPROVED, second_page
        assert second_row["parameters_hex"] == approved_hex, second_row
        assert second_row["parameters_digest"] == approved_digest, second_row
        assert second_row["approval_id"] == APPROVAL, second_row
        assert second_row["approved_by_membership_id"], second_row
        assert second_row["approval_withdrawn_at_epoch_microseconds"] is None, second_row
        assert isinstance(second_row["review_reserved_at_epoch_microseconds"], int), second_row
        assert isinstance(first_row["approval_id"], str), first_row
        assert first_row["approval_id"] != APPROVAL, first_row
        assert isinstance(first_row["approval_withdrawn_at_epoch_microseconds"], int), first_row
        assert isinstance(first_row["review_reserved_at_epoch_microseconds"], int), first_row
        assert first_row["parameters_hex"] == pending_hex, first_row
        forbidden = {"auth_user_id", "user_id", "token", "token_digest", "private_key", "public_key_hex", "key_fingerprint"}
        assert not forbidden.intersection(first_row), first_row
        assert not forbidden.intersection(second_row), second_row
        foreign_page = rpc("sentinel_managed_plan_page", {
            "p_org": org,
            "p_asset": asset,
            "p_before_created_at_epoch_microseconds": None,
            "p_before_id": None,
            "p_limit": 1,
        }, jwt("authenticated", FOREIGN_USER))
        assert foreign_page is None, foreign_page
        reserved_audit = psql_scalar(pg_port, f"""
          select count(*) from public.sentinel_managed_audit_events
          where organization_id='{org}' and action='reserve_review'
            and outcome='reserved_for_review' and actor_role='tenant_admin'
            and detail->>'target_plan_id'='{PLAN_PENDING}'
        """)
        already_audit = psql_scalar(pg_port, f"""
          select count(*) from public.sentinel_managed_audit_events
          where organization_id='{org}' and action='reserve_review'
            and outcome='already_reserved' and actor_role='tenant_admin'
            and detail->>'target_plan_id'='{PLAN_PENDING}'
        """)
        assert reserved_audit == "1", reserved_audit
        assert already_audit == "1", already_audit
        print("SENTINEL LIVE MANAGED PLAN REVIEW RESERVATION PASSED")
        print("SENTINEL LIVE MANAGED PLAN READ PASSED")
        verified = subprocess.run(
            [sys.executable, str(ROOT / "tool" / "sentinel_audit_verify.py"), str(audit_export_path)],
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
        )
        print(verified.stdout, end="")
        assert verified.returncode == 0, (verified.returncode, verified.stdout)
        assert "row(s) verified" in verified.stdout, verified.stdout
        print("SENTINEL LIVE POSTGREST CORE PASSED")
    finally:
        for process in edge_processes:
            process.terminate()
            try:
                process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait(timeout=5)
        if proxy is not None:
            proxy.shutdown()
            proxy.server_close()
        subprocess.run(["docker", "rm", "-f", REST], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        subprocess.run(["docker", "rm", "-f", PG], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        shutil.rmtree(tempdir, ignore_errors=True)


if __name__ == "__main__":
    main()
