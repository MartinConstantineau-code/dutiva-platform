"""Invest browser evidence for preview-accessible behavior.

Build the disposable debug preview shape first (the preview core feature is
compiled into debug web-core builds only):
  tool/build_web_core.sh invest --dev
  cd apps/invest && flutter build web --debug --wasm --no-web-resources-cdn \
    --dart-define=DUTIVA_PREVIEW=true \
    --dart-define=DUTIVA_PREVIEW_NOW=2027-01-15T12:00:00 --base-href /app/

Then run:
  python3 apps/invest/test/browser_copyable_text.py

The preview book is synthetic, offline sample data. This is automated
debug-build browser-engine evidence, not release-WASM, physical-browser,
physical-assistive-technology, pointer-drag, production-deployment or
signed-in synchronization evidence. It covers the shared copyable-text
component and the realized-export browser-zone integration.
"""

from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import re
import tempfile
from threading import Thread
import unittest
import sys

from playwright.sync_api import sync_playwright

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tool"))
from browser_test_support import launch_persistent_context


ROOT = Path(__file__).resolve().parents[1]
WEB = ROOT / "build" / "web"
USER_TEXT = "How much of my portfolio is XEQT?"
ASSISTANT_TEXT = "XEQT is about 32% of your portfolio"
BROWSERS = ("chromium", "firefox", "webkit")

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


class Handler(SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
        self.send_header("Cross-Origin-Resource-Policy", "same-origin")
        super().end_headers()

    def send_error(self, code, message=None, explain=None):
        if code == 404:
            body = (WEB / "index.html").read_bytes()
            self.send_response(200)
            self.send_header("Content-Type", "text/html")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        super().send_error(code, message, explain)

    def log_message(self, *_args):
        pass


def serve():
    web_root = tempfile.TemporaryDirectory()
    (Path(web_root.name) / "app").symlink_to(WEB, target_is_directory=True)
    server = ThreadingHTTPServer(("127.0.0.1", 0), partial(Handler, directory=web_root.name))
    server.web_root = web_root
    thread = Thread(target=server.serve_forever, daemon=True)
    thread.start()
    return server


def stop_server(server):
    server.shutdown()
    server.server_close()
    server.web_root.cleanup()


def semantic_label(page, text, *, exact=False):
    match = "=" if exact else "*="
    return page.locator(f"flt-semantics[aria-label{match}{json.dumps(text)}]")


def assert_chromium_keyboard_copy_text(case, page, text):
    # The conversation row's semantic group is wider than the right-aligned
    # bubble. Click near its right end, where the rendered words are.
    locator = semantic_label(page, text, exact=True)
    box = locator.bounding_box()
    case.assertIsNotNone(box)
    page.mouse.click(box["x"] + box["width"] * 0.9, box["y"] + box["height"] / 2)
    page.keyboard.press("Control+a")
    # Selection is a Flutter frame update; copying in the same input burst can
    # reach the browser before that frame commits.
    page.wait_for_timeout(300)
    page.keyboard.press("Control+c")
    page.wait_for_timeout(250)
    case.assertEqual(page.evaluate("navigator.clipboard.readText()"), text)


def assert_chromium_accessibility_exact_text(case, page, text):
    session = page.context.new_cdp_session(page)
    try:
        session.send("Accessibility.enable")
        nodes = session.send("Accessibility.getFullAXTree")["nodes"]
    finally:
        session.detach()
    names = [
        str(node.get("name", {}).get("value", ""))
        for node in nodes
        if not node.get("ignored", False)
    ]
    case.assertIn(text, names, [name[:160] for name in names if name][:20])


class InvestCopyableTextBrowserTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if not (WEB / "index.html").exists():
            raise unittest.SkipTest("build apps/invest for the web first")
        source_wasm = ROOT / "web" / "pkg" / "dutiva_bridge_bg.wasm"
        built_wasm = WEB / "pkg" / "dutiva_bridge_bg.wasm"
        if not source_wasm.exists() or not built_wasm.exists():
            raise unittest.SkipTest("run tool/build_web_core.sh invest --dev, then the web build")
        if source_wasm.read_bytes() != built_wasm.read_bytes():
            raise RuntimeError("build/web has a stale web core; rerun the Invest web build")
        bridge_sources = [
            *list((ROOT.parent.parent / "core" / "dutiva-core" / "src").rglob("*.rs")),
            *list((ROOT.parent.parent / "packages" / "dutiva_bridge" / "rust" / "src").rglob("*.rs")),
        ]
        newest_source = max(path.stat().st_mtime for path in bridge_sources)
        if source_wasm.stat().st_mtime < newest_source:
            raise RuntimeError("web/pkg has a stale web core; rerun tool/build_web_core.sh invest --dev")
        cls.server = serve()
        cls.addClassCleanup(stop_server, cls.server)
        cls.url = f"http://localhost:{cls.server.server_port}/app/"
        cls.playwright = sync_playwright().start()
        cls.addClassCleanup(cls.playwright.stop)

    def open_page(self, browser_name):
        profile = tempfile.TemporaryDirectory()
        self.addCleanup(profile.cleanup)
        permissions = (
            ["clipboard-read", "clipboard-write"] if browser_name == "chromium" else []
        )
        context = launch_persistent_context(
            self.playwright,
            browser_name,
            profile.name,
            headless=True,
            locale="en-CA",
            viewport={"width": 1280, "height": 720},
            permissions=permissions,
        )
        self.addCleanup(context.close)
        page = context.pages[0] if context.pages else context.new_page()
        page.goto(f"{self.url}tally", wait_until="domcontentloaded", timeout=60000)
        return page

    def test_preview_user_message_is_browser_accessible(self):
        for browser_name in BROWSERS:
            with self.subTest(browser=browser_name):
                page = self.open_page(browser_name)
                thread = page.get_by_role(
                    "button", name=re.compile(f"^{re.escape(USER_TEXT)}")
                )
                thread.wait_for(state="visible", timeout=45000)
                thread.click()
                semantic_label(page, ASSISTANT_TEXT).wait_for(timeout=15000)
                user = semantic_label(page, USER_TEXT, exact=True)
                user.wait_for(timeout=15000)
                if browser_name == "chromium":
                    assert_chromium_accessibility_exact_text(self, page, USER_TEXT)
                    assert_chromium_keyboard_copy_text(self, page, USER_TEXT)

    def open_export_page(self, browser_name, timezone):
        profile = tempfile.TemporaryDirectory()
        self.addCleanup(profile.cleanup)
        context = launch_persistent_context(
            self.playwright,
            browser_name,
            profile.name,
            headless=True,
            locale="en-CA",
            viewport={"width": 500, "height": 900},
            timezone_id=timezone,
        )
        self.addCleanup(context.close)
        context.add_init_script(script=SHARE_CAPTURE_INIT)
        page = context.pages[0] if context.pages else context.new_page()
        page.goto(f"{self.url}portfolio", wait_until="domcontentloaded", timeout=60000)
        page.get_by_text("Preview: sample accounts", exact=False).first.wait_for(timeout=45000)
        return page

    def open_preview_trades_export(self, browser_name, timezone):
        page = self.open_export_page(browser_name, timezone)
        scroll_until_text(page, "Trades 1 trade").click(timeout=10000)
        page.get_by_text("Trades waiting for you", exact=False).first.wait_for(timeout=15000)
        scroll_until_text(page, "Share the CSV", exact=True).click(timeout=10000)
        return page

    def test_preview_export_follows_the_browser_iana_zone(self):
        expected_row = "preview-o3,2,255.10,240.00,30.20,2026-12-31T10:30:00Z,USD"
        for browser_name in BROWSERS:
            for timezone, included in (
                ("Pacific/Kiritimati", True),
                ("Pacific/Pago_Pago", False),
            ):
                with self.subTest(browser=browser_name, timezone=timezone):
                    page = self.open_preview_trades_export(browser_name, timezone)
                    if included:
                        deadline = page.evaluate("performance.now()") + 10000
                        while page.evaluate("performance.now()") < deadline:
                            if page.evaluate("window.__shares.length"):
                                break
                            page.wait_for_timeout(100)
                        shares = page.evaluate("window.__shares")
                        self.assertEqual(len(shares), 1)
                        csv = shares[0]["text"]
                        self.assertEqual(
                            csv,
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


if __name__ == "__main__":
    unittest.main()
