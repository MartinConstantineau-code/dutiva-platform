"""Browser regression checks with Chrome's virtual WebAuthn authenticator.

Run with Python Playwright and Chrome installed:
  python3 apps/invest/test/browser_vault.py
"""

from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import os
from pathlib import Path
from shutil import which
from threading import Thread
import unittest

from playwright.sync_api import sync_playwright

WEB = Path(__file__).resolve().parents[1] / "web"
SHELL = b"""<!doctype html>
<script src="/vault_store.js"></script>
<script src="/passkey_lock.js"></script>
<script src="/vault_passkey.js"></script>
"""

READ_MODE = """() => new Promise((resolve, reject) => {
  const open = indexedDB.open('dutiva-invest', 1);
  open.onerror = () => reject(open.error);
  open.onsuccess = () => {
    const db = open.result;
    const read = db.transaction('keys').objectStore('keys').get('db');
    read.onerror = () => { db.close(); reject(read.error); };
    read.onsuccess = () => {
      const record = read.result;
      const mode = record?.wrap ? (record.pending ? 'pending' : 'device')
        : (record?.passkey ? 'passkey' : 'empty');
      db.close();
      resolve(mode);
    };
  };
})"""

SAVE_FIXTURE = """async () => {
  const store = dutivaVault('invest');
  const key = await store.key();
  const wrap = await crypto.subtle.importKey('raw', key, 'AES-GCM', false, ['encrypt']);
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const payload = new TextEncoder().encode('unsynced portfolio fixture');
  const ciphertext = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, wrap, payload));
  await store.save(new Uint8Array([...iv, ...ciphertext]));
  return [...await store.load()];
}"""

OPEN_FIXTURE = """async () => {
  const store = dutivaVault('invest');
  const key = await store.key();
  const wrap = await crypto.subtle.importKey('raw', key, 'AES-GCM', false, ['decrypt']);
  const saved = await store.load();
  const raw = await crypto.subtle.decrypt({ name: 'AES-GCM', iv: saved.slice(0, 12) }, wrap, saved.slice(12));
  return new TextDecoder().decode(raw);
}"""

CANCEL_ASSERTION = """() => {
  // Simulate dismissal of the platform dialog on the next request.
  const request = navigator.credentials.get;
  navigator.credentials.get = function () {
    navigator.credentials.get = request;
    throw new DOMException('Cancelled by the test user', 'NotAllowedError');
  };
}"""

CHANGE_PRF_RESULT = """() => {
  // Exercise a changed PRF result without changing the enrolled credential.
  const request = navigator.credentials.get;
  navigator.credentials.get = async function (options) {
    navigator.credentials.get = request;
    const assertion = await request.call(navigator.credentials, options);
    assertion.getClientExtensionResults = () => ({
      prf: { results: { first: new Uint8Array(32).fill(7).buffer } }
    });
    return assertion;
  };
}"""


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


class BrowserVaultTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        server = ThreadingHTTPServer(("127.0.0.1", 0), partial(Handler, directory=WEB))
        thread = Thread(target=server.serve_forever, daemon=True)
        thread.start()
        cls.addClassCleanup(server.server_close)
        cls.addClassCleanup(server.shutdown)
        cls.url = f"http://localhost:{server.server_port}/"
        playwright = sync_playwright().start()
        cls.addClassCleanup(playwright.stop)
        cls.browser = playwright.chromium.launch(
            executable_path=os.environ.get("CHROME_BIN") or which("google-chrome"),
        )
        cls.addClassCleanup(cls.browser.close)

    def setUp(self):
        self.context = self.browser.new_context()
        self.addCleanup(self.context.close)
        self.page = self.context.new_page()
        self.page.goto(self.url)
        self.cdp = self.context.new_cdp_session(self.page)
        self.cdp.send("WebAuthn.enable")

    def enroll(self, has_prf, transport="internal"):
        self.cdp.send(
            "WebAuthn.addVirtualAuthenticator",
            {
                "options": {
                    "protocol": "ctap2",
                    "ctap2Version": "ctap2_1",
                    "transport": transport,
                    "hasResidentKey": True,
                    "hasUserVerification": True,
                    "isUserVerified": True,
                    "hasPrf": has_prf,
                },
            },
        )
        self.page.evaluate("dutivaInvestVault.configure(true)")
        self.assertTrue(self.page.evaluate("dutivaInvestVault.enroll()"))

    def assert_fixture_opens(self):
        self.assertEqual(self.page.evaluate(OPEN_FIXTURE), "unsynced portfolio fixture")

    def test_existing_vault_survives_cancel_migration_reload_and_turning_off(self):
        original = self.page.evaluate(SAVE_FIXTURE)
        self.enroll(has_prf=True)
        self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assertEqual(self.page.evaluate(READ_MODE), "pending")

        self.page.reload()
        self.page.evaluate("dutivaInvestVault.configure(true)")
        self.page.evaluate(CANCEL_ASSERTION)
        self.assertFalse(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assertEqual(self.page.evaluate(READ_MODE), "pending")
        self.assert_fixture_opens()

        self.page.evaluate(CHANGE_PRF_RESULT)
        self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assertEqual(self.page.evaluate(READ_MODE), "pending")
        self.assert_fixture_opens()

        self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assertEqual(self.page.evaluate(READ_MODE), "passkey")
        self.assert_fixture_opens()

        self.page.reload()
        self.assertTrue(self.page.evaluate("dutivaInvestVault.sealed()"))
        self.page.evaluate("localStorage.removeItem('dutiva-lock-credential')")
        self.assertFalse(
            self.page.evaluate("dutivaVault('invest').key().then(() => true, () => false)")
        )
        self.page.evaluate(CHANGE_PRF_RESULT)
        self.assertFalse(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assertEqual(self.page.evaluate(READ_MODE), "passkey")
        self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assert_fixture_opens()

        self.page.evaluate(CANCEL_ASSERTION)
        self.assertFalse(self.page.evaluate("dutivaInvestVault.disable()"))
        self.assertEqual(self.page.evaluate(READ_MODE), "passkey")
        self.assertTrue(self.page.evaluate("dutivaInvestVault.disable()"))
        self.assertEqual(self.page.evaluate(READ_MODE), "device")
        self.assert_fixture_opens()
        self.assertEqual(
            self.page.evaluate("async () => [...await dutivaVault('invest').load()]"),
            original,
        )

    def test_unsupported_authenticator_keeps_device_wrapping(self):
        self.page.evaluate(SAVE_FIXTURE)
        self.enroll(has_prf=False)
        for _ in range(2):
            self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assertEqual(self.page.evaluate(READ_MODE), "device")
        self.assert_fixture_opens()

    def test_flag_off_does_not_migrate_device_wrapping(self):
        self.page.evaluate(SAVE_FIXTURE)
        self.enroll(has_prf=True)
        self.page.reload()
        for _ in range(2):
            self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assertEqual(self.page.evaluate(READ_MODE), "device")
        self.assert_fixture_opens()

    def test_virtual_security_key_can_protect_the_saved_vault(self):
        self.page.evaluate(SAVE_FIXTURE)
        self.enroll(has_prf=True, transport="usb")
        for _ in range(2):
            self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assertEqual(self.page.evaluate(READ_MODE), "passkey")
        self.assert_fixture_opens()

    def test_a_wrapping_in_progress_cannot_bring_back_a_reset_vault(self):
        self.page.evaluate(SAVE_FIXTURE)
        self.enroll(has_prf=True)
        self.page.evaluate("""() => {
          const encrypt = crypto.subtle.encrypt.bind(crypto.subtle);
          crypto.subtle.encrypt = async (...args) => {
            await new Promise(resolve => { self.resumeEncryption = resolve; });
            return encrypt(...args);
          };
          self.unlockInFlight = dutivaInvestVault.unlock(true);
        }""")
        self.page.wait_for_function("typeof self.resumeEncryption === 'function'")
        other = self.context.new_page()
        other.goto(self.url)
        self.assertTrue(other.evaluate("dutivaVault('invest').forgetIfClosed()"))
        self.page.evaluate("self.resumeEncryption()")
        self.assertFalse(self.page.evaluate("self.unlockInFlight"))
        self.assertEqual(self.page.evaluate(READ_MODE), "empty")
        self.assertIsNone(self.page.evaluate("dutivaVault('invest').load()"))

    def test_a_locked_tab_cannot_reset_an_open_vault(self):
        self.assertTrue(self.page.evaluate("dutivaVault('invest').claim(false)"))
        original = self.page.evaluate(SAVE_FIXTURE)
        other = self.context.new_page()
        other.goto(self.url)
        self.assertFalse(other.evaluate("dutivaVault('invest').forgetIfClosed()"))
        self.assertEqual(other.evaluate("async () => [...await dutivaVault('invest').load()]"), original)
        self.assert_fixture_opens()


if __name__ == "__main__":
    unittest.main()
