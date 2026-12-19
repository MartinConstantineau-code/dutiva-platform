"""Browser-vault storage compatibility smoke in Chromium, Firefox and WebKit.

Run with Python Playwright and its browser binaries installed:
  python3 apps/invest/test/browser_vault_matrix.py

WebKit is exercised in a persistent profile: Playwright's ephemeral WebKit
profile exposes the OPFS API but its backing store fails transiently, while a
persistent profile is the browser-shaped storage surface this smoke needs.
"""

from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import tempfile
from pathlib import Path
from threading import Thread
import unittest

from playwright.sync_api import sync_playwright

WEB = Path(__file__).resolve().parents[1] / "web"
SHELL = b"""<!doctype html>
<script src="/vault_store.js"></script>
"""


class Handler(SimpleHTTPRequestHandler):
    def do_GET(self):
        if self.path != "/":
            return super().do_GET()
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.end_headers()
        self.wfile.write(SHELL)

    def log_message(self, *_args):
        pass


def key_record_exists(page):
    return page.evaluate(
        """async () => {
            const db = await new Promise((resolve, reject) => {
                const open = indexedDB.open('dutiva-invest', 1);
                open.onupgradeneeded = () => open.result.createObjectStore('keys');
                open.onsuccess = () => resolve(open.result);
                open.onerror = () => reject(open.error);
            });
            try {
                return await new Promise((resolve, reject) => {
                    const tx = db.transaction('keys', 'readonly');
                    const read = tx.objectStore('keys').get('db');
                    read.onsuccess = () => resolve(read.result !== undefined);
                    read.onerror = () => reject(read.error);
                });
            } finally {
                db.close();
            }
        }"""
    )


class BrowserVaultMatrixTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        server = ThreadingHTTPServer(("127.0.0.1", 0), partial(Handler, directory=WEB))
        thread = Thread(target=server.serve_forever, daemon=True)
        thread.start()
        cls.addClassCleanup(server.server_close)
        cls.addClassCleanup(server.shutdown)
        cls.url = f"http://localhost:{server.server_port}/"
        cls.playwright = sync_playwright().start()
        cls.addClassCleanup(cls.playwright.stop)

    def open_page(self, browser_name):
        profile = tempfile.TemporaryDirectory()
        self.addCleanup(profile.cleanup)
        context = getattr(self.playwright, browser_name).launch_persistent_context(profile.name)
        self.addCleanup(context.close)
        page = context.pages[0] if context.pages else context.new_page()
        page.goto(self.url)
        return page

    def test_vault_bytes_and_key_survive_reload_then_forget(self):
        for browser_name in ("chromium", "firefox", "webkit"):
            with self.subTest(browser=browser_name):
                page = self.open_page(browser_name)
                self.assertTrue(
                    page.evaluate("!!navigator.storage && !!navigator.storage.getDirectory"),
                    "OPFS storage API is present",
                )

                first_key = page.evaluate("async () => [...await dutivaVault('invest').key()]")
                self.assertEqual(len(first_key), 32)
                page.evaluate(
                    "async () => await dutivaVault('invest').save(new Uint8Array([1, 2, 3]))"
                )

                page.goto(self.url)
                self.assertEqual(
                    page.evaluate("async () => [...await dutivaVault('invest').key()]"),
                    first_key,
                )
                self.assertEqual(
                    page.evaluate("async () => [...await dutivaVault('invest').load()]"),
                    [1, 2, 3],
                )

                page.evaluate("async () => await dutivaVault('invest').forget()")
                self.assertIsNone(page.evaluate("dutivaVault('invest').load()"))
                self.assertFalse(key_record_exists(page), "forget removes the wrapped key")

                page.goto(self.url)
                self.assertIsNone(page.evaluate("dutivaVault('invest').load()"))
                self.assertFalse(
                    key_record_exists(page), "erasure survives reload without resurrection"
                )
                replacement_key = page.evaluate("async () => [...await dutivaVault('invest').key()]")
                self.assertEqual(len(replacement_key), 32)
                self.assertNotEqual(replacement_key, first_key)


if __name__ == "__main__":
    unittest.main()
