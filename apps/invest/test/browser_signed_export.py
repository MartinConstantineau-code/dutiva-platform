"""Signed-in Invest release-browser realized-export evidence.

Build the release browser artifact first, with the loopback fixture's public
address compiled into it:

  tool/build_web_core.sh invest
  cd apps/invest && flutter build web --release --wasm --no-web-resources-cdn \
    --dart-define=SUPABASE_URL=http://127.0.0.1:<fixture-port> \
    --dart-define=SUPABASE_ANON_KEY=fixture-anon-key --base-href /app/

Then run with the same port:

  DUTIVA_INVEST_BROWSER_PORT=<fixture-port> \
    python3 apps/invest/test/browser_signed_export.py

The PostgreSQL and PostgREST containers are disposable loopback-only fixtures.
They prove the signed-in browser/runtime transport path; they are not a
Supabase project, production deployment, production migration or member-data
test.
"""

from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import re
import secrets
import shutil
import sys
import tempfile
import threading
import time
import unittest
import urllib.error
import urllib.request

from playwright.sync_api import sync_playwright

APP = Path(__file__).resolve().parents[1]
REPO = APP.parents[1]
WEB = APP / "build" / "web"
BACKEND_TESTS = REPO / "backends" / "invest" / "supabase" / "tests"
sys.path.insert(0, str(BACKEND_TESTS))

import row_sync_postgrest as fixture  # noqa: E402

BROWSERS = ("chromium", "firefox", "webkit")
EMAIL = "browser-export@test.dev"
ACCOUNT_ID = "67676767-0000-4000-8000-000000000001"
ORDER_ID = "67676767-0000-4000-8000-000000000002"
FILL_ID = "67676767-0000-4000-8000-000000000003"

SHARE_CAPTURE_INIT = """
window.__shares = [];
Object.defineProperty(Navigator.prototype, 'canShare', {
  value: function () { return true; }, configurable: true
});
Object.defineProperty(Navigator.prototype, 'share', {
  value: function (data) {
    window.__shares.push({ text: data.text, title: data.title, url: data.url });
    return Promise.resolve();
  }, configurable: true
});
"""


def scroll_semantics(page, amount=700):
    page.mouse.move(250, 500)
    page.mouse.wheel(0, amount)
    page.wait_for_timeout(250)


def scroll_until_text(page, text, *, exact=False):
    locator = page.get_by_text(text, exact=exact).first
    for _ in range(14):
        if locator.count():
            return locator
        scroll_semantics(page)
    raise AssertionError(f"browser semantics never exposed: {text}")


class SignedExportHandler(SimpleHTTPRequestHandler):
    """One loopback origin for the static app and its Supabase-shaped API."""

    postgrest_port = 0
    realized_export_requests = 0
    realized_export_lock = threading.Lock()
    protocol_version = "HTTP/1.1"

    def end_headers(self):
        self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
        self.send_header("Cross-Origin-Resource-Policy", "same-origin")
        super().end_headers()

    def log_message(self, *_args):
        pass

    def send_error(self, code, message=None, explain=None):
        if code == 404 and self.path.startswith("/app"):
            body = (WEB / "index.html").read_bytes()
            self.send_response(200)
            self.send_header("Content-Type", "text/html")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        super().send_error(code, message, explain)

    def do_GET(self):
        if not self.handle_gateway():
            super().do_GET()

    def do_POST(self):
        if not self.handle_gateway():
            print(f"unhandled fixture POST {self.path}", file=sys.stderr)
            self.answer_json(405, {"message": "method not allowed"})

    def do_PATCH(self):
        if not self.handle_gateway():
            self.answer_json(405, {"message": "method not allowed"})

    def do_DELETE(self):
        if not self.handle_gateway():
            self.answer_json(405, {"message": "method not allowed"})

    def answer_json(self, status: int, value):
        raw = json.dumps(value, separators=(",", ":")).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def session_payload(self):
        now = int(time.time())
        return {
            "access_token": fixture.jwt(fixture.USER_ID, now + 3600, EMAIL),
            "refresh_token": "browser-export-fixture-refresh",
            "token_type": "bearer",
            "expires_in": 3600,
            "user": {"id": fixture.USER_ID, "email": EMAIL},
        }

    def request_body(self) -> bytes:
        length = int(self.headers.get("content-length") or 0)
        return self.rfile.read(length) if length else b"{}"

    def handle_auth(self) -> bool:
        if self.path.startswith("/auth/v1/verify") and self.command == "POST":
            try:
                payload = json.loads(self.request_body())
            except json.JSONDecodeError:
                payload = {}
            if payload.get("email") != EMAIL or payload.get("token") != "123456":
                self.answer_json(400, {"code": "otp_invalid", "message": "invalid code"})
            else:
                self.answer_json(200, self.session_payload())
            return True
        if self.path.startswith("/auth/v1/token") and self.command == "POST":
            try:
                payload = json.loads(self.request_body())
            except json.JSONDecodeError:
                payload = {}
            if payload.get("refresh_token") != "browser-export-fixture-refresh":
                self.answer_json(
                    400,
                    {"code": "refresh_token_not_found", "message": "missing refresh token"},
                )
            else:
                self.answer_json(200, self.session_payload())
            return True
        if self.path.startswith("/auth/v1/user") and self.command == "GET":
            if not self.headers.get("authorization", "").startswith("Bearer "):
                self.answer_json(
                    401,
                    {"code": "no_authorization", "message": "missing bearer token"},
                )
            else:
                self.answer_json(200, {"id": fixture.USER_ID, "email": EMAIL})
            return True
        if self.path.startswith("/auth/v1/otp") and self.command == "POST":
            # Consume the JSON body before answering: HTTP/1.1 reuses the
            # connection for the verification POST that follows.
            self.request_body()
            self.answer_json(200, {})
            return True
        if self.path.startswith("/auth/v1/logout") and self.command == "POST":
            self.send_response(204)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return True
        return False

    def read_authorized_rows(self, path: str):
        request = urllib.request.Request(
            f"http://127.0.0.1:{self.postgrest_port}{path}",
            headers={"authorization": self.headers.get("authorization", "")},
        )
        try:
            with urllib.request.urlopen(request, timeout=20) as response:
                return response.status, json.loads(response.read() or b"null")
        except urllib.error.HTTPError as error:
            try:
                return error.code, json.loads(error.read() or b"null")
            except json.JSONDecodeError:
                return error.code, None

    def handle_functions(self) -> bool:
        if not self.path.startswith("/functions/v1/invest-ai") or self.command != "POST":
            return False
        try:
            payload = json.loads(self.request_body())
        except json.JSONDecodeError:
            payload = {}
        if payload.get("action") != "calls":
            self.answer_json(400, {"error": "unsupported_action"})
            return True
        call_status, calls = self.read_authorized_rows("/invest_calls?select=*")
        score_status, scores = self.read_authorized_rows("/invest_call_scores?select=*")
        theme_status, theme_rows = self.read_authorized_rows("/invest_idea_themes?select=theme")
        if call_status != 200 or score_status != 200 or theme_status != 200:
            self.answer_json(502, {"error": "fixture_read_failed"})
        else:
            themes = [row["theme"] for row in theme_rows]
            self.answer_json(200, {
                "calls": calls,
                "scores": scores,
                "ideaThemes": themes,
                "ideaThemesCustomized": bool(themes),
            })
        return True

    def proxy_rest(self) -> bool:
        prefix = "/rest/v1"
        if not self.path.startswith(prefix + "/"):
            return False
        length = int(self.headers.get("content-length") or 0)
        body = self.rfile.read(length) if length else None
        if self.command == "POST" and self.path.startswith(
            "/rest/v1/rpc/invest_realized_fills_export"
        ):
            with SignedExportHandler.realized_export_lock:
                SignedExportHandler.realized_export_requests += 1
        headers = {}
        skipped = {"host", "content-length", "connection", "accept-encoding"}
        for name, value in self.headers.items():
            if name.lower() not in skipped:
                headers[name] = value
        upstream = urllib.request.Request(
            f"http://127.0.0.1:{self.postgrest_port}{self.path[len(prefix):]}",
            data=body,
            method=self.command,
            headers=headers,
        )
        try:
            with urllib.request.urlopen(upstream, timeout=20) as response:
                raw = response.read()
                status = response.status
                response_headers = response.headers
        except urllib.error.HTTPError as error:
            raw = error.read()
            status = error.code
            response_headers = error.headers
        except OSError as error:
            self.answer_json(502, {"message": f"fixture upstream failure: {error}"})
            return True
        if status >= 400:
            print(
                f"fixture upstream failure {self.command} {self.path} -> {status}: {raw[:500]!r}",
                file=sys.stderr,
                flush=True,
            )
        self.send_response(status)
        for name in ("Content-Type", "Content-Range", "Preference-Applied"):
            value = response_headers.get(name)
            if value:
                self.send_header(name, value)
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        if raw:
            self.wfile.write(raw)
        return True

    def handle_gateway(self) -> bool:
        if self.handle_auth():
            return True
        if self.handle_functions():
            return True
        return self.proxy_rest()


def start_backend():
    if not shutil.which("docker"):
        raise RuntimeError("docker is required for the disposable PostgreSQL/PostgREST containers")
    if not shutil.which("psql"):
        raise RuntimeError("psql is required for the disposable PostgreSQL fixture")

    suffix = f"{os.getpid()}-{int(time.time())}"
    pg_name = f"invest-browser-export-pg-{suffix}"
    rest_name = f"invest-browser-export-rest-{suffix}"
    pg_port = fixture.free_port()
    rest_port = fixture.free_port()
    fixture.docker(
        "run", "--rm", "-d", "--name", pg_name,
        "-e", "POSTGRES_PASSWORD=postgres",
        "-p", f"127.0.0.1:{pg_port}:5432",
        fixture.POSTGRES_IMAGE,
    )
    rest_started = False
    try:
        deadline = time.time() + 30
        first_success = None
        while True:
            ready = fixture.docker("exec", pg_name, "pg_isready", "-U", "postgres", check=False)
            if ready.returncode == 0:
                try:
                    probe = fixture.psql_scalar(pg_port, "select 1")
                except RuntimeError:
                    probe = ""
                if probe == "1":
                    if first_success is None:
                        first_success = time.time()
                    elif time.time() - first_success >= 2:
                        break
                else:
                    first_success = None
            if time.time() >= deadline:
                raise RuntimeError("disposable PostgreSQL did not become ready")
            # The image first listens on a temporary initialization server,
            # stops it, then starts the durable one; require readiness to
            # survive that restart interval.
            time.sleep(0.2)

        fixture.psql(pg_port, "-f", BACKEND_TESTS / "local_shims.sql")
        migrations = REPO / "backends" / "invest" / "supabase" / "migrations"
        for migration in sorted(migrations.glob("*.sql")):
            fixture.psql(pg_port, "-f", migration)
        rest_password = secrets.token_urlsafe(18)
        fixture.psql(pg_port, "-c", "\n".join([
            f"create role authenticator login password '{rest_password}' noinherit;",
            "grant anon, authenticated to authenticator;",
            "insert into auth.users (id, email, email_confirmed_at) values "
            f"('{fixture.USER_ID}', '{EMAIL}', now());",
            "insert into public.invest_access (user_id, role, granted_by) values "
            f"('{fixture.USER_ID}', 'client', 'browser-fixture');",
        ]))
        rest_uri = f"postgresql://authenticator:{rest_password}@127.0.0.1:{pg_port}/postgres"
        fixture.docker(
            "run", "--rm", "-d", "--name", rest_name, "--network", "host",
            "-e", f"PGRST_DB_URI={rest_uri}",
            "-e", "PGRST_DB_SCHEMAS=public",
            "-e", "PGRST_DB_ANON_ROLE=anon",
            "-e", f"PGRST_JWT_SECRET={fixture.JWT_SECRET}",
            "-e", f"PGRST_SERVER_PORT={rest_port}",
            fixture.POSTGREST_IMAGE,
        )
        rest_started = True
        fixture.wait_for_postgrest(rest_port)
        return {
            "pg_name": pg_name,
            "rest_name": rest_name,
            "pg_port": pg_port,
            "rest_port": rest_port,
        }
    except Exception:
        if rest_started:
            fixture.docker("rm", "-f", rest_name, check=False)
        fixture.docker("rm", "-f", pg_name, check=False)
        raise


def stop_backend(backend):
    fixture.docker("rm", "-f", backend["rest_name"], check=False)
    fixture.docker("rm", "-f", backend["pg_name"], check=False)


def seed_boundary_sale(pg_port: int, year: int):
    instant = f"{year - 1}-12-31T10:30:00Z"
    sql_instant = f"{year - 1}-12-31 10:30:00+00"
    fixture.psql(pg_port, "-c", f"""
delete from public.invest_order_fills where user_id = '{fixture.USER_ID}';
delete from public.invest_orders where user_id = '{fixture.USER_ID}';
delete from public.invest_accounts where user_id = '{fixture.USER_ID}';
insert into public.invest_accounts (id, user_id, name, kind, base_currency)
values ('{ACCOUNT_ID}', '{fixture.USER_ID}', 'Browser TFSA', 'paper', 'CAD');
insert into public.invest_orders (
  id, user_id, account_id, asset_class, symbol, side, quantity, mode,
  order_type, status, executed_price, executed_at
) values (
  '{ORDER_ID}', '{fixture.USER_ID}', '{ACCOUNT_ID}', 'etf', 'VTI', 'sell', 2,
  'paper', 'market', 'executed', 255.10, '{sql_instant}'
);
insert into public.invest_order_fills (
  id, order_id, user_id, account_id, asset_class, symbol, side, quantity,
  price, currency, avg_cost_at_fill, filled_at
) values (
  '{FILL_ID}', '{ORDER_ID}', '{fixture.USER_ID}', '{ACCOUNT_ID}', 'etf', 'VTI',
  'sell', 2, 255.10, 'USD', 240.00, '{sql_instant}'
);
""")
    return f"{instant[:-1]}.000000Z"


def serve_app(postgrest_port: int, port: int):
    web_root = tempfile.TemporaryDirectory()
    (Path(web_root.name) / "app").symlink_to(WEB, target_is_directory=True)
    SignedExportHandler.postgrest_port = postgrest_port
    server = ThreadingHTTPServer(
        ("127.0.0.1", port), partial(SignedExportHandler, directory=web_root.name)
    )
    server.web_root = web_root
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    return server


def stop_app(server):
    server.shutdown()
    server.server_close()
    server.web_root.cleanup()


def click_text(page, text, *, exact=True):
    page.get_by_text(text, exact=exact).first.click(timeout=10000)


def type_field(page, label: str, text: str):
    locator = page.get_by_label(label, exact=True).first
    if not locator.count():
        locator = page.locator(f"input[aria-label={json.dumps(label)}]").first
    locator.wait_for(timeout=15000)
    locator.click()
    # A newly created Flutter web input re-creates its platform input on first
    # focus; typing in the same input burst can swallow the first character.
    page.wait_for_timeout(250)
    page.keyboard.press("Control+a")
    page.keyboard.type(text, delay=20)


class SignedExportBrowserTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.fixture_port = int(os.environ.get("DUTIVA_INVEST_BROWSER_PORT", "0"))
        if cls.fixture_port == 0:
            raise RuntimeError(
                "DUTIVA_INVEST_BROWSER_PORT must name the loopback fixture port "
                "compiled into the build"
            )
        if not (WEB / "index.html").exists():
            raise unittest.SkipTest("build apps/invest for the web first")
        source_wasm = APP / "web" / "pkg" / "dutiva_bridge_bg.wasm"
        built_wasm = WEB / "pkg" / "dutiva_bridge_bg.wasm"
        if not source_wasm.exists() or not built_wasm.exists():
            raise unittest.SkipTest("run tool/build_web_core.sh invest, then the web build")
        if source_wasm.read_bytes() != built_wasm.read_bytes():
            raise RuntimeError("build/web has a stale web core; rerun the Invest web build")
        bridge_sources = [
            *list((REPO / "core" / "dutiva-core" / "src").rglob("*.rs")),
            *list((REPO / "packages" / "dutiva_bridge" / "rust" / "src").rglob("*.rs")),
        ]
        newest_source = max(path.stat().st_mtime for path in bridge_sources)
        if source_wasm.stat().st_mtime < newest_source:
            raise RuntimeError(
                "web/pkg has a stale web core; rerun tool/build_web_core.sh invest"
            )
        compiled_url = f"127.0.0.1:{cls.fixture_port}".encode()
        if compiled_url not in (WEB / "main.dart.wasm").read_bytes():
            raise RuntimeError(
                "build/web does not carry the fixture port compiled into this harness"
            )
        cls.backend = start_backend()
        cls.addClassCleanup(stop_backend, cls.backend)
        cls.server = serve_app(cls.backend["rest_port"], cls.fixture_port)
        cls.addClassCleanup(stop_app, cls.server)
        cls.url = f"http://127.0.0.1:{cls.fixture_port}/app/"
        cls.playwright = sync_playwright().start()
        cls.addClassCleanup(cls.playwright.stop)

    def open_signed_export(self, browser_name, timezone):
        profile = tempfile.TemporaryDirectory()
        self.addCleanup(profile.cleanup)
        context = getattr(self.playwright, browser_name).launch_persistent_context(
            profile.name,
            headless=True,
            locale="en-CA",
            viewport={"width": 500, "height": 900},
            timezone_id=timezone,
        )
        self.addCleanup(context.close)
        context.add_init_script(script=SHARE_CAPTURE_INIT)
        page = context.pages[0] if context.pages else context.new_page()
        page.goto("about:blank")
        year = page.evaluate("new Date().getFullYear()")
        expected_filled_at = seed_boundary_sale(self.backend["pg_port"], year)
        page.goto(f"{self.url}portfolio", wait_until="domcontentloaded", timeout=60000)
        page.get_by_text("Sign in", exact=True).first.wait_for(timeout=45000)
        type_field(page, "Email", EMAIL)
        click_text(page, "Email me a link")
        page.get_by_text("Check your email", exact=True).first.wait_for(timeout=15000)
        type_field(page, "The 6-digit code in the email", "123456")
        click_text(page, "Sign in with the code")
        page.get_by_role(
            "button", name=re.compile(r"Trades[\s\S]*Nothing is waiting")
        ).first.click(timeout=45000)
        page.get_by_text(
            "Trades waiting for you. Nothing happens on its own.", exact=True
        ).first.wait_for(timeout=15000)
        with SignedExportHandler.realized_export_lock:
            export_requests_before = SignedExportHandler.realized_export_requests
        scroll_until_text(page, "Share the CSV", exact=True).click(timeout=10000)
        return page, expected_filled_at, export_requests_before

    def test_signed_in_release_export_follows_the_browser_iana_zone(self):
        for browser_name in BROWSERS:
            for timezone, included in (
                ("Pacific/Kiritimati", True),
                ("Pacific/Pago_Pago", False),
            ):
                with self.subTest(browser=browser_name, timezone=timezone):
                    page, filled_at, export_requests_before = self.open_signed_export(
                        browser_name, timezone
                    )
                    expected_row = f"{ORDER_ID},2,255.10,240.00,30.20,{filled_at},USD"
                    if included:
                        deadline = page.evaluate("performance.now()") + 10000
                        while page.evaluate("performance.now()") < deadline:
                            if page.evaluate("window.__shares.length"):
                                break
                            page.wait_for_timeout(100)
                        shares = page.evaluate("window.__shares")
                        self.assertEqual(len(shares), 1)
                        self.assertEqual(
                            shares[0]["text"],
                            "order_id,quantity,price,avg_cost_at_fill,realized_pnl,filled_at,currency\r\n"
                            + expected_row
                            + "\r\n",
                        )
                    else:
                        page.get_by_text("No sales recorded this year.", exact=True).first.wait_for(
                            timeout=10000
                        )
                        page.wait_for_timeout(500)
                        self.assertEqual(page.evaluate("window.__shares"), [])
                    with SignedExportHandler.realized_export_lock:
                        export_requests = (
                            SignedExportHandler.realized_export_requests - export_requests_before
                        )
                    self.assertEqual(export_requests, 1)


if __name__ == "__main__":
    unittest.main()
