#!/usr/bin/env python3
"""Real-browser proof that product vault namespaces do not overwrite each other.

The fixture deliberately runs several product names in one browser origin. That
is stricter than the deployed product-origin boundary for the storage keying
itself: invest, hosted wellness and an own-server wellness vault must still keep
separate bytes and keys. A mutated shared-filename fixture must fail the same
probe, so the test cannot pass merely because the browser happened to retain
state loosely.
"""
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import os
from pathlib import Path
from shutil import which
import tempfile
from threading import Thread
import unittest

from playwright.sync_api import sync_playwright

from browser_test_support import launch_persistent_context

WEB = Path(__file__).resolve().parents[1] / 'apps' / 'invest' / 'web'
PRODUCTS = ('invest', 'wellness', 'wellness-deadbeef')
BYTES = {
    'invest': [1, 2, 3],
    'wellness': [4, 5, 6],
    'wellness-deadbeef': [7, 8, 9],
}


class Handler(SimpleHTTPRequestHandler):
    mutate_shared_file = False

    def do_GET(self):
        if self.path == '/':
            body = b'<!doctype html><script src="/vault_store.js"></script>'
            self.send_response(200)
            self.send_header('Content-Type', 'text/html')
            self.send_header('Content-Length', str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path == '/vault_store.js' and self.mutate_shared_file:
            original = (WEB / 'vault_store.js').read_text(encoding='utf-8')
            source = original.replace('var file = name + \'.vault\';', "var file = 'shared.vault';")
            source = source.replace(
                "indexedDB.open('dutiva-' + name, 1)",
                "indexedDB.open('dutiva-shared', 1)",
            )
            assert source != original
            body = source.encode()
            self.send_response(200)
            self.send_header('Content-Type', 'application/javascript')
            self.send_header('Content-Length', str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        super().do_GET()

    def log_message(self, *_args):
        pass


def key_record_exists(page, name):
    return page.evaluate(
        f"""async () => {{
            const db = await new Promise((resolve, reject) => {{
                const open = indexedDB.open('dutiva-{name}', 1);
                open.onupgradeneeded = () => open.result.createObjectStore('keys');
                open.onsuccess = () => resolve(open.result);
                open.onerror = () => reject(open.error);
            }});
            try {{
                return await new Promise((resolve, reject) => {{
                    const tx = db.transaction('keys', 'readonly');
                    const read = tx.objectStore('keys').get('db');
                    read.onsuccess = () => resolve(read.result !== undefined);
                    read.onerror = () => reject(read.error);
                }});
            }} finally {{
                db.close();
            }}
        }}"""
    )


def probe(page, url):
    page.goto(url)
    keys = {}
    for name in PRODUCTS:
        keys[name] = page.evaluate(f"async () => [...await dutivaVault('{name}').key()]")
        page.evaluate(
            f"async () => await dutivaVault('{name}').save(new Uint8Array({BYTES[name]}))"
        )
    page.goto(url)
    after_reload = {
        name: page.evaluate(f"async () => [...(await dutivaVault('{name}').load() || [])]")
        for name in PRODUCTS
    }
    keys_after_reload = {
        name: page.evaluate(f"async () => [...await dutivaVault('{name}').key()]")
        for name in PRODUCTS
    }
    page.evaluate("async () => await dutivaVault('wellness').forget()")
    page.goto(url)
    after_forget = {
        name: page.evaluate(f"async () => [...(await dutivaVault('{name}').load() || [])]")
        for name in PRODUCTS
    }
    key_records_after_forget = {name: key_record_exists(page, name) for name in PRODUCTS}
    keys_after_forget = {
        name: page.evaluate(f"async () => [...await dutivaVault('{name}').key()]")
        for name in ('invest', 'wellness-deadbeef')
    }
    return {
        'keys': keys,
        'after_reload': after_reload,
        'keys_after_reload': keys_after_reload,
        'after_forget': after_forget,
        'key_records_after_forget': key_records_after_forget,
        'keys_after_forget': keys_after_forget,
    }


class CrossProductBrowserIsolationTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.playwright = sync_playwright().start()
        cls.addClassCleanup(cls.playwright.stop)
        cls.executable = os.environ.get('CHROME_BIN') or which('google-chrome') or which('chromium')

    def open_page(self, browser_name='chromium', mutate=False):
        handler = type('FixtureHandler', (Handler,), {'mutate_shared_file': mutate})
        server = ThreadingHTTPServer(('127.0.0.1', 0), partial(handler, directory=WEB))
        thread = Thread(target=server.serve_forever, daemon=True)
        thread.start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        profile = tempfile.TemporaryDirectory()
        self.addCleanup(profile.cleanup)
        launch = {}
        if browser_name == 'chromium' and self.executable:
            launch['executable_path'] = self.executable
        context = launch_persistent_context(
            self.playwright, browser_name, profile.name, **launch)
        self.addCleanup(context.close)
        page = context.pages[0] if context.pages else context.new_page()
        return page, f'http://localhost:{server.server_port}/'

    def assert_exact_isolation(self, result):
        self.assertEqual(BYTES, result['after_reload'])
        self.assertEqual([], result['after_forget']['wellness'])
        self.assertEqual(BYTES['invest'], result['after_forget']['invest'])
        self.assertEqual(BYTES['wellness-deadbeef'], result['after_forget']['wellness-deadbeef'])
        unique_keys = {tuple(value) for value in result['keys'].values()}
        self.assertEqual(len(PRODUCTS), len(unique_keys))
        self.assertEqual(result['keys'], result['keys_after_reload'])
        self.assertEqual(
            {'invest': True, 'wellness': False, 'wellness-deadbeef': True},
            result['key_records_after_forget'],
        )
        self.assertEqual(result['keys']['invest'], result['keys_after_forget']['invest'])
        self.assertEqual(
            result['keys']['wellness-deadbeef'],
            result['keys_after_forget']['wellness-deadbeef'],
        )

    def test_product_vault_namespaces_survive_reload_and_targeted_erasure(self):
        for browser_name in ('chromium', 'firefox', 'webkit'):
            with self.subTest(browser=browser_name):
                page, url = self.open_page(browser_name)
                self.assert_exact_isolation(probe(page, url))

    def test_shared_filename_mutation_breaks_the_probe(self):
        page, url = self.open_page('chromium', mutate=True)
        result = probe(page, url)
        unique_keys = {tuple(value) for value in result['keys'].values()}
        self.assertTrue(
            result['after_reload'] != BYTES or len(unique_keys) != len(PRODUCTS),
            'shared storage mutation must visibly break byte or key isolation',
        )


if __name__ == '__main__':
    unittest.main(verbosity=2)
