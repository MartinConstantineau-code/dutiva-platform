#!/usr/bin/env python3
"""Disposable live edge evidence for HR Advisor external-effect recovery.

The harness uses a freshly migrated disposable PostgreSQL database, bare
PostgREST, a Supabase-shaped local auth/rest/functions proxy, the real copied
Deno edge handlers, and a deterministic local provider double. It never uses a
production project, member datum, provider credential, or network egress.
"""
import base64
import hashlib
import hmac
import importlib.util
import json
import os
from pathlib import Path
import secrets
import shutil
import socket
import subprocess
import tempfile
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ROOT = Path(__file__).resolve().parents[1]
HR = ROOT / "backends" / "hr" / "supabase"
FUNCTIONS = HR / "functions"
DENO = Path(shutil.which("deno") or "/home/ubuntu/toolchain/deno/deno")
JWT_SECRET = "disposable-hr-advisor-live-secret-32b"
USER = "11111111-1111-4111-8111-111111111111"
EMAIL = "owner@example.test"
ORG = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"
PG = "dutiva-hr-advisor-live-pg"
REST = "dutiva-hr-advisor-live-rest"


def free_port():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


REST_PORT = free_port()
PROXY_PORT = free_port()
PROVIDER_PORT = free_port()
ADVISOR_PORT = free_port()
INVITE_PORT = free_port()


def run(args, **kwargs):
    return subprocess.run(args, check=True, text=True, **kwargs)


def docker(*args, **kwargs):
    return run(["docker", *args], **kwargs)


def jwt_part(value):
    raw = json.dumps(value, separators=(",", ":")).encode()
    return base64.urlsafe_b64encode(raw).rstrip(b"=")


def jwt(role, sub=None):
    header = jwt_part({"alg": "HS256", "typ": "JWT"})
    body = {"role": role, "iat": 1766000000, "exp": 1899000000}
    if sub:
        body["sub"] = sub
        body["email"] = EMAIL
    payload = jwt_part(body)
    sig = hmac.new(JWT_SECRET.encode(), header + b"." + payload, hashlib.sha256).digest()
    return (header + b"." + payload + b"." + base64.urlsafe_b64encode(sig).rstrip(b"=")).decode()


USER_JWT = jwt("authenticated", USER)
SERVICE_JWT = jwt("service_role")


class ProviderState:
    lock = threading.Lock()
    posts = 0
    accepted = 0
    keys = {}
    dropped = set()
    drop_next_initial = False
    response_delay = 0.0
    request_started = threading.Event()
    release_response = threading.Event()
    requests = []

    @classmethod
    def reset(cls):
        with cls.lock:
            cls.posts = 0
            cls.accepted = 0
            cls.keys = {}
            cls.dropped = set()
            cls.drop_next_initial = False
            cls.response_delay = 0.0
            cls.request_started.clear()
            cls.release_response.clear()
            cls.requests = []

    @classmethod
    def counts(cls):
        with cls.lock:
            return cls.posts, cls.accepted, len(cls.requests)


class MockProvider(BaseHTTPRequestHandler):
    def do_POST(self):
        if self.path != "/emails":
            self.send_error(404)
            return
        length = int(self.headers.get("content-length") or "0")
        if length > 64 * 1024:
            self.send_error(413)
            return
        raw = self.rfile.read(length)
        key = self.headers.get("Idempotency-Key") or ""
        with ProviderState.lock:
            ProviderState.posts += 1
            known = key in ProviderState.keys
            if known:
                message_id = ProviderState.keys[key]
                drop = False
                delay = 0.0
            else:
                ProviderState.accepted += 1
                message_id = f"local-provider-{ProviderState.accepted}"
                ProviderState.keys[key] = message_id
                ProviderState.requests.append({
                    "key": key,
                    "body": json.loads(raw.decode() or "{}"),
                })
                drop = ProviderState.drop_next_initial and key not in ProviderState.dropped
                if drop:
                    ProviderState.dropped.add(key)
                delay = ProviderState.response_delay
        ProviderState.request_started.set()
        if drop:
            self.close_connection = True
            return
        if delay:
            ProviderState.release_response.wait(delay)
        payload = json.dumps({"id": message_id}, separators=(",", ":")).encode()
        self.send_response(200)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def log_message(self, *_args):
        return


class SupabaseShapeProxy(BaseHTTPRequestHandler):
    """Test-only local `/auth/v1`, `/rest/v1`, `/functions/v1` adapter."""

    def do_GET(self):
        if self.path.startswith("/auth/v1/user"):
            token = (self.headers.get("authorization") or "").removeprefix("Bearer ")
            if token != USER_JWT:
                payload = json.dumps({"message": "invalid JWT"}).encode()
                status = 401
            else:
                payload = json.dumps({
                    "id": USER,
                    "aud": "authenticated",
                    "role": "authenticated",
                    "email": EMAIL,
                }).encode()
                status = 200
            self.send_response(status)
            self.send_header("content-type", "application/json")
            self.send_header("content-length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)
            return
        self.forward()

    def forward(self):
        length = int(self.headers.get("content-length") or "0")
        body = self.rfile.read(length) if length else None
        path = self.path
        upstream = None
        if path.startswith("/rest/v1"):
            upstream = f"http://127.0.0.1:{REST_PORT}{(path[len('/rest/v1'):] or '/')}"
        elif path.startswith("/functions/v1/send-signing-invite"):
            upstream = f"http://127.0.0.1:{INVITE_PORT}/"
        else:
            self.send_error(404)
            return
        req = urllib.request.Request(upstream, data=body, method=self.command)
        for name, value in self.headers.items():
            if name.lower() not in {"host", "content-length", "connection"}:
                req.add_header(name, value)
        try:
            with urllib.request.urlopen(req, timeout=30) as response:
                payload = response.read()
                status = response.status
                headers = response.headers.items()
        except urllib.error.HTTPError as response:
            payload = response.read()
            status = response.code
            headers = response.headers.items()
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


def canonical_json(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"), sort_keys=True)


def sql_literal(value):
    return "'" + str(value).replace("'", "''") + "'"


def psql(port, sql):
    env = os.environ.copy()
    env["PGPASSWORD"] = "test"
    run([
        "psql", "-X", "-q", "-v", "ON_ERROR_STOP=1", "-h", "127.0.0.1", "-p", str(port),
        "-U", "postgres", "-d", "postgres", "-c", sql,
    ], env=env, stdout=subprocess.DEVNULL)


def psql_scalar(port, sql):
    env = os.environ.copy()
    env["PGPASSWORD"] = "test"
    return subprocess.check_output([
        "psql", "-X", "-A", "-t", "-v", "ON_ERROR_STOP=1", "-h", "127.0.0.1", "-p", str(port),
        "-U", "postgres", "-d", "postgres", "-c", sql,
    ], env=env, text=True).strip()


def post_json(url, body, token=USER_JWT, timeout=30):
    req = urllib.request.Request(
        url,
        data=json.dumps(body, separators=(",", ":")).encode(),
        method="POST",
        headers={
            "authorization": f"Bearer {token}",
            "apikey": "disposable-anon-key",
            "content-type": "application/json",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as response:
            return response.status, json.loads(response.read() or b"{}")
    except urllib.error.HTTPError as response:
        raw = response.read() or b"{}"
        try:
            payload = json.loads(raw)
        except json.JSONDecodeError:
            payload = {"raw": raw.decode(errors="replace")}
        return response.code, payload


def apply_migrations(pg_port):
    spec = importlib.util.spec_from_file_location("hra", ROOT / "tool" / "backend_hr_apply_sql.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    env = os.environ.copy()
    env.update(
        PGHOST="127.0.0.1",
        PGPORT=str(pg_port),
        PGUSER="postgres",
        PGPASSWORD="test",
        PGDATABASE="postgres",
    )
    original = os.environ.copy()
    os.environ.update(env)
    try:
        module.psql_file(module.SHIMS)
        with tempfile.TemporaryDirectory(prefix="hr-advisor-sql-") as tmp:
            tmpdir = Path(tmp)
            module.psql_file(module.predecessor_baseline_sql(tmpdir))
            for path in sorted((module.HR / "legacy-migrations").glob("*.sql")):
                module.psql_file(module.rewritten_sql(path, tmpdir))
            baseline = (
                module.predecessor_tables()
                | module.MANUAL_BASELINE
                | module.migration_created_tables(module.HR / "legacy-migrations")
            )
            for path in sorted((module.HR / "migrations").glob("*.sql")):
                module.psql_file(module.rewritten_sql(path, tmpdir, baseline))
    finally:
        os.environ.clear()
        os.environ.update(original)
    rest_password = secrets.token_urlsafe(18)
    psql(pg_port, f"""
      do $$
      begin
        if not exists (select 1 from pg_roles where rolname = 'authenticator') then
          create role authenticator login password '{rest_password}' noinherit;
        else
          alter role authenticator login password '{rest_password}' noinherit;
        end if;
      end $$;
      grant anon, authenticated, service_role to authenticator;
      -- Hosted Supabase projects carry broad service-role table/function
      -- grants as part of the platform baseline. Stock PostgreSQL does not;
      -- reproduce that baseline here without weakening authenticated RLS.
      grant select, insert, update, delete on all tables in schema public to service_role;
      grant usage, select on all sequences in schema public to service_role;
      grant execute on all functions in schema public to service_role;
    """)
    return rest_password


def copy_functions(tmpdir):
    target = tmpdir / "functions"
    shutil.copytree(FUNCTIONS / "_shared", target / "_shared")
    shutil.copytree(FUNCTIONS / "advisor-agent-action", target / "advisor-agent-action")
    shutil.copytree(FUNCTIONS / "send-signing-invite", target / "send-signing-invite")
    advisor = target / "advisor-agent-action" / "index.ts"
    invite = target / "send-signing-invite" / "index.ts"
    resend = target / "_shared" / "resendSend.ts"
    for path, port in ((advisor, ADVISOR_PORT), (invite, INVITE_PORT)):
        text = path.read_text()
        text = text.replace(
            "Deno.serve(async (req)",
            f"Deno.serve({{ hostname: '127.0.0.1', port: {port} }}, async (req)",
            1,
        )
        path.write_text(text)
    resend.write_text(resend.read_text().replace(
        "https://api.resend.com/emails",
        f"http://127.0.0.1:{PROVIDER_PORT}/emails",
    ))
    return target


def start_function(directory, name, log):
    env = os.environ.copy()
    env.update({
        "SUPABASE_URL": f"http://127.0.0.1:{PROXY_PORT}",
        "SUPABASE_ANON_KEY": "disposable-anon-key",
        "SUPABASE_SERVICE_ROLE_KEY": SERVICE_JWT,
        "RESEND_API_KEY": "disposable-provider-key",
        "SIGNING_EMAIL_FROM": "Dutiva Signature <signature@example.test>",
        "SITE_URL": "http://127.0.0.1:19999",
    })
    handle = open(log, "wb")
    return subprocess.Popen(
        [str(DENO), "run", "--allow-all", "index.ts"],
        cwd=directory / name,
        env=env,
        stdout=handle,
        stderr=subprocess.STDOUT,
    )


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


def seed_base(pg_port):
    psql(pg_port, f"""
      insert into auth.users(id, email) values ('{USER}', '{EMAIL}');
      insert into public.organizations(id, name, legal_name, plan, subscription_status)
        values ('{ORG}', 'Live Advisor Org', 'Live Advisor Org Inc.', 'pro', 'active');
      insert into public.organization_members(organization_id, user_id, role, status)
        values ('{ORG}', '{USER}', 'owner', 'active');
    """)


def seed_send_fixture(pg_port, doc_id, proposal_id, title):
    payload = {
        "title": title,
        "targetId": doc_id,
        "email": "signer@example.test",
        "name": "Synthetic Signer",
    }
    digest_parts = {
        "organization_id": ORG,
        "requested_by_user_id": USER,
        "tool_id": "documents.send_for_signature",
        "action_kind": "send",
        "payload": payload,
    }
    digest = hashlib.sha256(canonical_json(digest_parts).encode()).hexdigest()
    payload_sql = sql_literal(json.dumps(payload, separators=(",", ":")))
    psql(pg_port, f"""
      select set_config('request.jwt.claim.sub', '{USER}', true);
      select set_config('request.jwt.claim.role', 'authenticated', true);
      insert into public.hr_generated_documents(
        id, organization_id, ref, title_en, title_fr, template_tid,
        template_key, template_version, jurisdiction, status
      ) values (
        '{doc_id}', '{ORG}', 'DOC-{title}', '{title}', '{title}', 't01',
        't01', '1', 'ON', 'approved'
      );
      insert into public.hr_document_versions(
        organization_id, document_id, version_number, content_json
      ) values (
        '{ORG}', '{doc_id}', 1, '{{"title":"{title}"}}'::jsonb
      );
      insert into public.advisor_agent_proposals(
        id, organization_id, requested_by_user_id, tool_id, action_kind,
        payload, payload_digest, authorization_revision
      ) values (
        '{proposal_id}', '{ORG}', '{USER}', 'documents.send_for_signature', 'send',
        {payload_sql}::jsonb, '{digest}', '{hashlib.sha256(b'authority').hexdigest()}'
      );
    """)


def proposal_state(pg_port, proposal_id):
    return psql_scalar(pg_port, f"""
      select status || '|' || coalesce(execution_lease_at::text,'null') || '|' ||
        coalesce(error_code,'null')
      from public.advisor_agent_proposals where id='{proposal_id}'
    """)


def age_lease(pg_port, proposal_id):
    psql(pg_port, f"""
      update public.advisor_agent_proposals
      set execution_lease_at = now() - interval '6 minutes'
      where id = '{proposal_id}' and status = 'executing'
    """)


def set_role(pg_port, role):
    psql(pg_port, f"""
      update public.organization_members set role = '{role}'
      where organization_id = '{ORG}' and user_id = '{USER}'
    """)


def main():
    for name in (PG, REST):
        subprocess.run(["docker", "rm", "-f", name], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    tempdir = Path(tempfile.mkdtemp(prefix="hr-advisor-live-"))
    proxy = None
    provider = None
    processes = []
    completed = False
    try:
        docker("run", "--rm", "-d", "--name", PG, "-e", "POSTGRES_PASSWORD=test",
               "-p", "127.0.0.1::5432", "postgres:18", stdout=subprocess.DEVNULL)
        consecutive_ready = 0
        for _ in range(80):
            ready = subprocess.run(["docker", "exec", PG, "pg_isready", "-U", "postgres"],
                                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            consecutive_ready = consecutive_ready + 1 if ready.returncode == 0 else 0
            if consecutive_ready >= 4:
                break
            time.sleep(0.5)
        else:
            raise RuntimeError("PostgreSQL did not become ready")
        pg_port = int(subprocess.check_output(["docker", "port", PG, "5432/tcp"], text=True)
                      .strip().splitlines()[0].rsplit(":", 1)[1])
        print("applying disposable HR migrations", flush=True)
        rest_password = apply_migrations(pg_port)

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
        for _ in range(100):
            try:
                probe = urllib.request.Request(
                    f"http://127.0.0.1:{REST_PORT}/organizations?select=id&limit=1",
                    headers={"authorization": f"Bearer {SERVICE_JWT}", "apikey": "disposable-anon-key"},
                )
                with urllib.request.urlopen(probe, timeout=1) as response:
                    if response.status == 200:
                        break
            except Exception:
                time.sleep(0.2)
        else:
            logs = subprocess.run(["docker", "logs", REST], text=True, stdout=subprocess.PIPE,
                                  stderr=subprocess.STDOUT).stdout
            raise RuntimeError(f"PostgREST did not become ready\n{logs}")

        provider = ThreadingHTTPServer(("127.0.0.1", PROVIDER_PORT), MockProvider)
        threading.Thread(target=provider.serve_forever, daemon=True).start()
        proxy = ThreadingHTTPServer(("127.0.0.1", PROXY_PORT), SupabaseShapeProxy)
        threading.Thread(target=proxy.serve_forever, daemon=True).start()
        functions = copy_functions(tempdir)
        advisor_log = tempdir / "advisor.log"
        invite_log = tempdir / "invite.log"
        advisor = start_function(functions, "advisor-agent-action", advisor_log)
        invite = start_function(functions, "send-signing-invite", invite_log)
        processes.extend([advisor, invite])
        wait_port(ADVISOR_PORT, "advisor-agent-action", advisor, advisor_log)
        wait_port(INVITE_PORT, "send-signing-invite", invite, invite_log)

        seed_base(pg_port)
        advisor_url = f"http://127.0.0.1:{ADVISOR_PORT}/"

        print("drill: accepted provider response lost", flush=True)
        doc1 = "20000000-0000-4000-8000-000000000001"
        prop1 = "30000000-0000-4000-8000-000000000001"
        seed_send_fixture(pg_port, doc1, prop1, "UNCERTAIN")
        ProviderState.reset()
        ProviderState.drop_next_initial = True
        status, body = post_json(advisor_url, {
            "organization_id": ORG,
            "proposal_id": prop1,
            "lang": "en",
            "today": "2026-12-20",
        })
        assert status == 502 and body.get("error") == "invite_failed", (status, body)
        posts, accepted, _ = ProviderState.counts()
        assert (posts, accepted) == (1, 1), (posts, accepted)
        state1 = proposal_state(pg_port, prop1)
        assert state1.startswith("executing|"), state1
        recipient1 = psql_scalar(pg_port, f"""
          select coalesce(last_invite_sent_at::text,'null') || '|' ||
            coalesce(initial_invite_started_at::text,'null') || '|' ||
            coalesce(initial_invite_operation_key,'null')
          from public.hr_document_recipients where document_id='{doc1}'
        """)
        assert recipient1.startswith("null|") and not recipient1.endswith("|null"), recipient1

        status, body = post_json(advisor_url, {
            "organization_id": ORG,
            "proposal_id": prop1,
            "lang": "en",
            "today": "2026-12-20",
        })
        assert status == 409 and body.get("error") == "execution_in_progress", (status, body)
        assert ProviderState.counts()[:2] == (1, 1), ProviderState.counts()

        age_lease(pg_port, prop1)
        status, body = post_json(advisor_url, {
            "organization_id": ORG,
            "proposal_id": prop1,
            "lang": "en",
            "today": "2026-12-20",
        })
        assert status == 200 and body.get("status") == "done", (status, body)
        # The provider saw one retry HTTP request, but its idempotency ledger
        # still records exactly one logical acceptance for the same key.
        assert ProviderState.counts()[:2] == (2, 1), ProviderState.counts()
        assert proposal_state(pg_port, prop1).startswith("consumed|null|"), proposal_state(pg_port, prop1)
        audit_count = psql_scalar(pg_port, f"""
          select count(*) from public.hr_document_audit_events
          where document_id='{doc1}' and event_type='signing_invite_sent'
        """)
        assert audit_count == "1", audit_count
        print(
            "evidence idempotent_recovery http_posts=2 logical_accepts=1 "
            f"signing_invite_audit_rows={audit_count}",
            flush=True,
        )

        print("drill: expired unconfirmed reservation and revocation", flush=True)
        doc_expired = "20000000-0000-4000-8000-000000000003"
        prop_expired = "30000000-0000-4000-8000-000000000003"
        seed_send_fixture(pg_port, doc_expired, prop_expired, "EXPIRED")
        before_posts, before_accepted, _ = ProviderState.counts()
        status, body = post_json(advisor_url, {
            "organization_id": ORG,
            "proposal_id": prop_expired,
            "lang": "en",
            "today": "2026-12-20",
        })
        assert status == 502 and body.get("error") == "invite_failed", (status, body)
        posts, accepted, _ = ProviderState.counts()
        assert (posts - before_posts, accepted - before_accepted) == (1, 1), (
            posts - before_posts,
            accepted - before_accepted,
        )
        age_lease(pg_port, prop_expired)
        psql(pg_port, f"""
          update public.hr_document_recipients
          set initial_invite_started_at = now() - interval '23 hours 1 minute'
          where document_id = '{doc_expired}'
        """)
        status, body = post_json(advisor_url, {
            "organization_id": ORG,
            "proposal_id": prop_expired,
            "lang": "en",
            "today": "2026-12-20",
        })
        assert status == 502 and body.get("error") == "invite_failed", (status, body)
        posts, accepted, _ = ProviderState.counts()
        assert (posts - before_posts, accepted - before_accepted) == (1, 1), (
            posts - before_posts,
            accepted - before_accepted,
        )
        assert proposal_state(pg_port, prop_expired).startswith("executing|"), proposal_state(pg_port, prop_expired)

        set_role(pg_port, "member")
        age_lease(pg_port, prop_expired)
        lease_before = proposal_state(pg_port, prop_expired).split("|")[1]
        status, body = post_json(advisor_url, {
            "organization_id": ORG,
            "proposal_id": prop_expired,
            "lang": "en",
            "today": "2026-12-20",
        })
        assert status == 403 and body.get("error") == "not_allowed", (status, body)
        lease_after = proposal_state(pg_port, prop_expired).split("|")[1]
        assert lease_after == lease_before, (lease_before, lease_after)
        posts, accepted, _ = ProviderState.counts()
        assert (posts - before_posts, accepted - before_accepted) == (1, 1), (
            posts - before_posts,
            accepted - before_accepted,
        )
        set_role(pg_port, "owner")
        print(
            "evidence expired_reservation extra_provider_posts=0 "
            "revoked_recovery_provider_posts=0 lease_unchanged=true",
            flush=True,
        )

        print("drill: concurrent edge claim", flush=True)
        doc2 = "20000000-0000-4000-8000-000000000002"
        prop2 = "30000000-0000-4000-8000-000000000002"
        seed_send_fixture(pg_port, doc2, prop2, "CONCURRENT")
        before_posts, before_accepted, _ = ProviderState.counts()
        ProviderState.drop_next_initial = False
        ProviderState.response_delay = 20.0
        ProviderState.request_started.clear()
        ProviderState.release_response.clear()
        first_results = []
        second_results = []

        def compete(results):
            results.append(post_json(advisor_url, {
                "organization_id": ORG,
                "proposal_id": prop2,
                "lang": "en",
                "today": "2026-12-20",
            }, timeout=30))

        first = threading.Thread(target=compete, args=(first_results,))
        first.start()
        assert ProviderState.request_started.wait(10), "first execution did not reach the provider"
        second = threading.Thread(target=compete, args=(second_results,))
        second.start()
        second.join(15)
        assert not second.is_alive(), "second edge request timed out behind the held lease"
        assert len(second_results) == 1 and second_results[0][0] == 409, second_results
        assert second_results[0][1].get("error") == "execution_in_progress", second_results
        assert first.is_alive(), "first execution finished before the concurrency window"
        ProviderState.release_response.set()
        first.join(15)
        assert not first.is_alive(), "first edge request timed out"
        results = first_results + second_results
        assert len(results) == 2, results
        codes = sorted(result[0] for result in results)
        bodies = [result[1] for result in results]
        assert codes == [200, 409], (codes, bodies)
        assert any(body.get("error") == "execution_in_progress" for body in bodies), bodies
        posts_after, accepted_after, _ = ProviderState.counts()
        assert (posts_after - before_posts, accepted_after - before_accepted) == (1, 1), (
            posts_after - before_posts,
            accepted_after - before_accepted,
        )
        assert proposal_state(pg_port, prop2).startswith("consumed|null|"), proposal_state(pg_port, prop2)
        print(
            "evidence concurrent_claim statuses=200,409 provider_posts=1 logical_accepts=1",
            flush=True,
        )

        print("HR ADVISOR LIVE RECOVERY PASSED")
        completed = True
    finally:
        if not completed:
            print(f"debug tempdir preserved: {tempdir}")
            print(f"advisor log: {tempdir / 'advisor.log'}")
            print(f"invite log: {tempdir / 'invite.log'}")
        for process in processes:
            if process.poll() is None:
                process.kill()
        for process in processes:
            process.wait(timeout=5)
        if proxy:
            proxy.shutdown()
            proxy.server_close()
        if provider:
            provider.shutdown()
            provider.server_close()
        subprocess.run(["docker", "rm", "-f", REST], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        subprocess.run(["docker", "rm", "-f", PG], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if completed:
            shutil.rmtree(tempdir, ignore_errors=True)


if __name__ == "__main__":
    main()
