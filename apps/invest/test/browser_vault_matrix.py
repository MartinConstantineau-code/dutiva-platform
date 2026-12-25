"""Browser-vault storage compatibility smoke in Chromium, Firefox and WebKit.

Run with Python Playwright and its browser binaries installed:
  python3 apps/invest/test/browser_vault_matrix.py

WebKit is exercised in a persistent profile: Playwright's ephemeral WebKit
profile exposes the OPFS API but its backing store fails transiently, while a
persistent profile is the browser-shaped storage surface this smoke needs.
"""

from contextlib import suppress
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import os
import tempfile
from pathlib import Path
import signal
from threading import Thread
import time
import unittest
import sys

from playwright.sync_api import sync_playwright

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tool"))
from browser_test_support import launch_persistent_context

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


def browser_pids(profile):
    """Linux process ids whose command line belongs to this browser profile."""
    wanted = os.fsencode(profile)
    matches = []
    proc = Path("/proc")
    if not proc.is_dir():
        return matches
    for entry in proc.iterdir():
        if not entry.name.isdigit():
            continue
        try:
            command = (entry / "cmdline").read_bytes()
        except OSError:
            continue
        if wanted in command:
            matches.append(int(entry.name))
    return sorted(matches)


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

    def launch_page(self, browser_name, profile):
        context = launch_persistent_context(self.playwright, browser_name, profile)
        page = context.pages[0] if context.pages else context.new_page()
        page.goto(self.url)
        return context, page

    def open_page(self, browser_name):
        profile = tempfile.TemporaryDirectory()
        self.addCleanup(profile.cleanup)
        context, page = self.launch_page(browser_name, profile.name)
        self.addCleanup(context.close)
        return page

    def test_interrupted_write_leaves_prior_vault_whole(self):
        for browser_name in ("chromium", "firefox", "webkit"):
            with self.subTest(browser=browser_name):
                profile = tempfile.TemporaryDirectory()
                self.addCleanup(profile.cleanup)
                context, page = self.launch_page(browser_name, profile.name)
                try:
                    first_key = page.evaluate("async () => [...await dutivaVault('invest').key()]")
                    page.evaluate(
                        "async () => await dutivaVault('invest').save(new Uint8Array([1, 2, 3]))"
                    )
                    page.evaluate(
                        """() => {
                            const proto = FileSystemWritableFileStream.prototype;
                            window.__originalWrite = proto.write;
                            window.__writeStarted = false;
                            window.__chunksWritten = 0;
                            proto.write = async function(chunk) {
                                window.__writeStarted = true;
                                const bytes = chunk instanceof Uint8Array ? chunk : new Uint8Array(chunk);
                                const step = 64 * 1024;
                                for (let at = 0; at < bytes.length; at += step) {
                                    // Every chunk still goes through the browser's real writable.
                                    // slice copies the chunk: WebKit can otherwise write the view's
                                    // whole backing buffer rather than only the requested range.
                                    await window.__originalWrite.call(
                                        this,
                                        bytes.slice(at, Math.min(at + step, bytes.length)),
                                    );
                                    window.__chunksWritten += 1;
                                    await new Promise(resolve => setTimeout(resolve, 25));
                                }
                            };
                        }"""
                    )
                    page.evaluate(
                        """() => {
                            const bytes = new Uint8Array(8 * 1024 * 1024);
                            bytes.fill(9);
                            window.__saveDone = false;
                            window.__savePromise = dutivaVault('invest').save(bytes)
                                .then(() => { window.__saveDone = true; })
                                .catch(error => { window.__saveError = String(error); });
                            return true;
                        }"""
                    )
                    chunks = 0
                    deadline = time.monotonic() + 5
                    while time.monotonic() < deadline:
                        chunks = page.evaluate("window.__chunksWritten || 0")
                        if chunks >= 2:
                            break
                        time.sleep(0.02)
                    self.assertGreaterEqual(
                        chunks,
                        2,
                        "the browser must really be part-way through the replacement write",
                    )
                    self.assertFalse(
                        page.evaluate("window.__saveDone"),
                        "the replacement writable must still be open when the browser is killed",
                    )
                    pids = browser_pids(profile.name)
                    self.assertTrue(pids, "the disposable browser process must be identifiable")
                    for pid in pids:
                        with suppress(ProcessLookupError):
                            os.kill(pid, signal.SIGKILL)
                    time.sleep(0.5)
                finally:
                    with suppress(Exception):
                        context.close()

                context, page = self.launch_page(browser_name, profile.name)
                self.addCleanup(context.close)
                self.assertEqual(
                    page.evaluate("async () => [...await dutivaVault('invest').load()]"),
                    [1, 2, 3],
                    "an interrupted replacement must not expose a partial vault",
                )
                self.assertEqual(
                    page.evaluate("async () => [...await dutivaVault('invest').key()]"),
                    first_key,
                    "the wrapped key survives the killed browser write",
                )

                page.evaluate(
                    "async () => await dutivaVault('invest').save(new Uint8Array([4, 5, 6]))"
                )
                self.assertEqual(
                    page.evaluate("async () => [...await dutivaVault('invest').load()]"),
                    [4, 5, 6],
                    "the profile remains writable and the probe can distinguish new bytes",
                )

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
