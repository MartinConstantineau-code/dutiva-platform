"""Browser regression checks with a virtual WebAuthn authenticator.

Run with Python Playwright installed. Chrome is used when installed;
otherwise Playwright's bundled Chromium (as in CI) runs the same checks:
  python3 apps/invest/test/browser_vault.py
"""

from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import os
from pathlib import Path
from shutil import which
from threading import Thread
import time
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

CANCEL_CREATION = """() => {
  // Simulate dismissal of the enrolment dialog on the next request.
  const request = navigator.credentials.create;
  navigator.credentials.create = function () {
    navigator.credentials.create = request;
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

PERSISTENT_CHANGED_PRF_RESULT = """() => {
  // Exercise a permanent PRF change, as when a passkey is recreated.
  const request = navigator.credentials.get;
  navigator.credentials.get = async function (options) {
    const assertion = await request.call(navigator.credentials, options);
    assertion.getClientExtensionResults = () => ({
      prf: { results: { first: new Uint8Array(32).fill(7).buffer } }
    });
    return assertion;
  };
}"""


def gate_subtle(method):
    # Hold two matching WebCrypto calls until both concurrent unlocks reach
    # them, so the storage race does not depend on event-loop timing.
    return f"""() => {{
      const original = crypto.subtle.{method}.bind(crypto.subtle);
      let calls = 0;
      let release;
      const both = new Promise(resolve => {{ release = resolve; }});
      const timer = setTimeout(release, 250);
      crypto.subtle.{method} = (...args) => {{
        calls += 1;
        if (calls === 2) {{
          clearTimeout(timer);
          crypto.subtle.{method} = original;
          release();
        }}
        return both.then(() => original(...args));
      }};
    }}"""



REPLACE_KEY = """async () => {
  const store = dutivaVault('invest');
  const replacement = new Uint8Array(32).fill(9);
  replacement[0] = 1;
  await store.replaceKey(replacement);
  return [...await store.key()];
}"""

REPLACE_PASSKEY_RECORD = """async () => {
  const store = dutivaVault('invest');
  const original = [...await store.key()];
  const open = indexedDB.open('dutiva-invest', 1);
  const db = await new Promise((resolve, reject) => {
    open.onerror = () => reject(open.error);
    open.onsuccess = () => resolve(open.result);
  });
  try {
    await new Promise((resolve, reject) => {
      const tx = db.transaction('keys', 'readwrite');
      const object = tx.objectStore('keys');
      const read = object.get('db');
      read.onsuccess = () => {
        read.result.passkey = { test: true };
        object.put(read.result, 'db');
      };
      tx.oncomplete = resolve;
      tx.onerror = () => reject(tx.error);
      tx.onabort = () => reject(tx.error);
    });
    const replacement = new Uint8Array(32).fill(7);
    const error = await store.replaceKey(replacement).then(() => '', (e) => e.message);
    const record = await new Promise((resolve, reject) => {
      const read = db.transaction('keys').objectStore('keys').get('db');
      read.onsuccess = () => resolve(read.result);
      read.onerror = () => reject(read.error);
    });
    const plain = new Uint8Array(await crypto.subtle.decrypt(
      { name: 'AES-GCM', iv: record.iv }, record.wrap, record.data
    ));
    return {
      error,
      passkey: record.passkey?.test === true,
      originalStillWrapped: [...plain].join(',') === original.join(','),
    };
  } finally {
    db.close();
  }
}"""

CORRUPT_PENDING = """async () => {
  const open = indexedDB.open('dutiva-invest', 1);
  const db = await new Promise((resolve, reject) => {
    open.onerror = () => reject(open.error);
    open.onsuccess = () => resolve(open.result);
  });
  try {
    await new Promise((resolve, reject) => {
      const tx = db.transaction('keys', 'readwrite');
      const store = tx.objectStore('keys');
      const read = store.get('db');
      read.onsuccess = () => {
        const record = read.result;
        new Uint8Array(record.pending.data)[0] ^= 1;
        store.put(record, 'db');
      };
      tx.oncomplete = resolve;
      tx.onerror = () => reject(tx.error);
    });
  } finally {
    db.close();
  }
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

        # A transiently different PRF result restages the pending wrapping
        # without touching the still-authoritative device wrapping. The next
        # correct result replaces that restaged copy, then one more unlock
        # promotes it.
        self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assertEqual(self.page.evaluate(READ_MODE), "pending")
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

    def test_a_sealed_vault_still_unlocks_when_the_preview_flag_is_removed(self):
        self.page.evaluate(SAVE_FIXTURE)
        self.enroll(has_prf=True)
        for _ in range(2):
            self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assertEqual(self.page.evaluate(READ_MODE), "passkey")

        self.page.reload()
        # No configure(true): a rolled-back build must still open what the
        # preview sealed, and must let the member restore device wrapping.
        self.assertTrue(self.page.evaluate("dutivaInvestVault.sealed()"))
        self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assert_fixture_opens()
        self.assertTrue(self.page.evaluate("dutivaInvestVault.disable()"))
        self.assertEqual(self.page.evaluate(READ_MODE), "device")
        self.assert_fixture_opens()

    def test_reenrolling_after_promotion_cannot_replace_the_sealing_passkey(self):
        self.page.evaluate(SAVE_FIXTURE)
        self.enroll(has_prf=True)
        for _ in range(2):
            self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assertEqual(self.page.evaluate(READ_MODE), "passkey")
        self.assertTrue(self.page.evaluate("dutivaInvestVault.enroll()"))

        self.page.reload()
        self.assertFalse(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assertEqual(self.page.evaluate(READ_MODE), "passkey")
        self.assertTrue(self.page.evaluate("dutivaInvestVault.sealed()"))
        self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assert_fixture_opens()

    def test_a_pending_migration_waits_while_the_flag_is_off_then_resumes(self):
        self.page.evaluate(SAVE_FIXTURE)
        self.enroll(has_prf=True)
        self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assertEqual(self.page.evaluate(READ_MODE), "pending")

        self.page.reload()
        self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assertEqual(self.page.evaluate(READ_MODE), "pending")
        self.assert_fixture_opens()

        self.page.reload()
        self.page.evaluate("dutivaInvestVault.configure(true)")
        self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assertEqual(self.page.evaluate(READ_MODE), "passkey")
        self.assert_fixture_opens()

    def test_a_permanently_changed_prf_result_rekeys_the_pending_wrapping(self):
        self.page.evaluate(SAVE_FIXTURE)
        self.enroll(has_prf=True)
        self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assertEqual(self.page.evaluate(READ_MODE), "pending")

        self.page.evaluate(PERSISTENT_CHANGED_PRF_RESULT)
        self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assertEqual(self.page.evaluate(READ_MODE), "pending")
        self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assertEqual(self.page.evaluate(READ_MODE), "passkey")
        self.assert_fixture_opens()

    def test_an_unreadable_pending_wrapping_is_restaged_from_the_device_copy(self):
        self.page.evaluate(SAVE_FIXTURE)
        self.enroll(has_prf=True)
        self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assertEqual(self.page.evaluate(READ_MODE), "pending")

        self.page.evaluate(CORRUPT_PENDING)
        self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assertEqual(self.page.evaluate(READ_MODE), "pending")
        self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assertEqual(self.page.evaluate(READ_MODE), "passkey")
        self.assert_fixture_opens()

    def test_a_display_unlock_cannot_read_the_vault_key_and_opening_is_single_use(self):
        self.page.evaluate(SAVE_FIXTURE)
        self.enroll(has_prf=True)
        for _ in range(2):
            self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assertEqual(self.page.evaluate(READ_MODE), "passkey")

        self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(false)"))
        self.assertFalse(
            self.page.evaluate("dutivaVault('invest').key().then(() => true, () => false)")
        )
        self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assert_fixture_opens()
        self.assertFalse(
            self.page.evaluate("dutivaVault('invest').key().then(() => true, () => false)")
        )

    def test_reenrolling_before_promotion_moves_the_pending_wrapping(self):
        self.page.evaluate(SAVE_FIXTURE)
        self.enroll(has_prf=True)
        self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assertEqual(self.page.evaluate(READ_MODE), "pending")

        self.assertTrue(self.page.evaluate("dutivaInvestVault.enroll()"))
        self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assertEqual(self.page.evaluate(READ_MODE), "pending")
        self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assertEqual(self.page.evaluate(READ_MODE), "passkey")
        self.assert_fixture_opens()

    def test_concurrent_migration_unlocks_eventually_promote_without_losing_the_vault(self):
        self.page.evaluate(SAVE_FIXTURE)
        self.enroll(has_prf=True)
        self.page.evaluate("""() => {
          const assertion = dutivaLock.assertion;
          dutivaLock.assertion = async (...args) => {
            const made = await assertion(...args);
            self.savedAssertion = made;
            return made;
          };
        }""")
        self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assertTrue(self.page.evaluate("dutivaVault('invest').forgetIfClosed()"))
        self.page.evaluate(SAVE_FIXTURE)
        self.page.evaluate(
            "dutivaLock.assertion = async () => self.savedAssertion"
        )
        self.page.evaluate(gate_subtle("encrypt"))

        results = self.page.evaluate(
            "async () => await Promise.all([dutivaInvestVault.unlock(true), dutivaInvestVault.unlock(true)])"
        )
        self.assertEqual(results, [True, True])
        self.assertEqual(self.page.evaluate(READ_MODE), "pending")
        self.assert_fixture_opens()
        self.page.evaluate(gate_subtle("decrypt"))

        results = self.page.evaluate(
            "async () => await Promise.all([dutivaInvestVault.unlock(true), dutivaInvestVault.unlock(true)])"
        )
        self.assertEqual(results, [True, True])
        self.assertEqual(self.page.evaluate(READ_MODE), "passkey")
        self.assert_fixture_opens()

    def test_an_opening_grant_expires_and_pagehide_discards_it(self):
        self.page.evaluate(SAVE_FIXTURE)
        self.enroll(has_prf=True)
        for _ in range(2):
            self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assertEqual(self.page.evaluate(READ_MODE), "passkey")

        self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.page.evaluate("window.dispatchEvent(new Event('pagehide'))")
        self.assertFalse(
            self.page.evaluate("dutivaVault('invest').key().then(() => true, () => false)")
        )

        self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.page.evaluate("""() => {
          const original = Date.now;
          const now = original.bind(Date);
          Date.now = () => now() + 10001;
          self.restoreNow = () => { Date.now = original; };
        }""")
        self.assertFalse(
            self.page.evaluate("dutivaVault('invest').key().then(() => true, () => false)")
        )
        self.page.evaluate("self.restoreNow()")
        self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assert_fixture_opens()

    def test_turning_off_before_promotion_drops_only_the_pending_wrapping(self):
        original = self.page.evaluate(SAVE_FIXTURE)
        self.enroll(has_prf=True)
        self.assertTrue(self.page.evaluate("dutivaInvestVault.unlock(true)"))
        self.assertEqual(self.page.evaluate(READ_MODE), "pending")

        self.assertTrue(self.page.evaluate("dutivaInvestVault.disable()"))
        self.assertEqual(self.page.evaluate(READ_MODE), "device")
        self.assert_fixture_opens()
        self.assertEqual(
            self.page.evaluate("async () => [...await dutivaVault('invest').load()]"),
            original,
        )

    def test_a_cancelled_enrolment_leaves_device_wrapping_untouched(self):
        self.page.evaluate(SAVE_FIXTURE)
        self.page.evaluate(CANCEL_CREATION)
        self.page.evaluate("dutivaInvestVault.configure(true)")
        self.assertFalse(self.page.evaluate("dutivaInvestVault.enroll()"))
        self.assertEqual(self.page.evaluate(READ_MODE), "device")
        self.assert_fixture_opens()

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

    def test_replace_key_updates_device_wrapping_and_refuses_passkeys(self):
        expected = [1] + [9] * 31
        self.assertEqual(self.page.evaluate(REPLACE_KEY), expected)

        refused = self.page.evaluate(REPLACE_PASSKEY_RECORD)
        self.assertEqual(refused["error"], "vault_passkey_required")
        self.assertTrue(refused["passkey"])
        self.assertTrue(refused["originalStillWrapped"])

        self.assertEqual(
            self.page.evaluate(
                "dutivaVault('invest').replaceKey(new Uint8Array(31)).then(() => '', (e) => e.message)"
            ),
            "vault_key_length",
        )

    def test_a_locked_tab_cannot_reset_an_open_vault(self):
        self.assertTrue(self.page.evaluate("dutivaVault('invest').claim(false)"))
        original = self.page.evaluate(SAVE_FIXTURE)
        other = self.context.new_page()
        other.goto(self.url)
        self.assertFalse(other.evaluate("dutivaVault('invest').forgetIfClosed()"))
        self.assertEqual(other.evaluate("async () => [...await dutivaVault('invest').load()]"), original)
        self.assert_fixture_opens()

    def test_a_second_tab_hears_open_elsewhere_without_a_timer(self):
        self.assertTrue(self.page.evaluate("dutivaVault('invest').claim(false)"))
        other = self.context.new_page()
        try:
            other.goto(self.url)
            started = time.monotonic()
            self.assertFalse(other.evaluate("dutivaVault('invest').claim(false)"))
            self.assertLess(time.monotonic() - started, 1.0)
        finally:
            other.close()

    def test_a_waiting_tab_can_claim_once_the_open_one_closes(self):
        self.assertTrue(self.page.evaluate("dutivaVault('invest').claim(false)"))
        other = self.context.new_page()
        other.goto(self.url)
        self.assertFalse(other.evaluate("dutivaVault('invest').claim(false)"))
        self.page.close()
        other.wait_for_event('framenavigated', timeout=3000)
        self.assertTrue(other.evaluate("dutivaVault('invest').claim(false)"))
        other.close()

    def test_takeover_waits_for_the_losing_window_final_flush(self):
        self.page.evaluate(SAVE_FIXTURE)
        self.page.evaluate(
            """async () => {
              const store = dutivaVault('invest');
              if (!await store.claim(false)) throw new Error('claim failed');
              window.dutivaVaultFlush = async () => {
                await new Promise(resolve => setTimeout(resolve, 350));
                await store.save(new Uint8Array([9, 8, 7]));
                localStorage.setItem('finalFlushComplete', '1');
              };
            }"""
        )

        other = self.context.new_page()
        try:
            other.goto(self.url)
            self.assertTrue(other.evaluate("dutivaVault('invest').claim(true)"))
            other.wait_for_function(
                "localStorage.getItem('finalFlushComplete') === '1'", timeout=3000
            )
            self.assertEqual(
                other.evaluate("async () => [...await dutivaVault('invest').load()]"),
                [9, 8, 7],
            )
        finally:
            other.close()

    def test_quota_failure_preserves_the_previous_vault_and_recovers(self):
        first = list(range(32))
        small_replacement = [4] * 32
        replacement = [7] * 64
        self.assertEqual(
            self.page.evaluate(
                """async () => {
                  const store = dutivaVault('invest');
                  await store.save(new Uint8Array(Array.from({ length: 32 }, (_, i) => i)));
                  return [...await store.load()];
                }"""
            ),
            first,
        )

        origin = self.url.rstrip('/')
        self.cdp.send(
            "Storage.overrideQuotaForOrigin",
            {"origin": origin, "quotaSize": 1024},
        )
        try:
            self.assertEqual(
                self.page.evaluate(
                    """async () => dutivaVault('invest')
                      .save(new Uint8Array(8192))
                      .then(() => '', (error) => error.name)"""
                ),
                "QuotaExceededError",
            )
            self.assertEqual(
                self.page.evaluate("async () => [...await dutivaVault('invest').load()]"),
                first,
            )
            self.assertEqual(
                self.page.evaluate(
                    """async () => dutivaVault('invest')
                      .save(new Uint8Array(32).fill(4))
                      .then(() => '', (error) => error.name)"""
                ),
                "",
            )
            self.assertEqual(
                self.page.evaluate("async () => [...await dutivaVault('invest').load()]"),
                small_replacement,
            )
        finally:
            self.cdp.send("Storage.overrideQuotaForOrigin", {"origin": origin})

        self.assertEqual(
            self.page.evaluate(
                """async () => {
                  const store = dutivaVault('invest');
                  await store.save(new Uint8Array(64).fill(7));
                  return [...await store.load()];
                }"""
            ),
            replacement,
        )


if __name__ == "__main__":
    unittest.main()
