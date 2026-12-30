"""Cross-product browser-vault recovery matrix in real compiled web shells.

Run after `tool/build_web_core.sh <product>` and a release-WASM Flutter build
for every product. `tool/cross_product_browser_recovery_matrix.sh` performs
both steps. Chromium and WebKit run in English; Firefox runs in French so the
compiled-shell matrix covers both catalogue languages without doubling it.
"""

from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import json
import os
import tempfile
import time
import unittest
from pathlib import Path
from threading import Thread

from playwright.sync_api import sync_playwright

from browser_test_support import launch_persistent_context

ROOT = Path(__file__).resolve().parents[1]
ALL_PRODUCTS = ("careers", "economie", "hr", "invest", "library", "ops", "press", "sentinel", "wellness")
_selected_products = tuple(
    product.strip()
    for product in os.environ.get("DUTIVA_BROWSER_PRODUCTS", "").split(",")
    if product.strip()
)
if _selected_products:
    unknown = sorted(set(_selected_products) - set(ALL_PRODUCTS))
    if unknown:
        raise RuntimeError(f"unknown browser recovery products: {unknown}")
    PRODUCTS = tuple(product for product in ALL_PRODUCTS if product in _selected_products)
else:
    PRODUCTS = ALL_PRODUCTS
EN = {
    "error": "This browser’s encrypted copy couldn’t be opened.",
    "start": "Start fresh on this browser",
    "empty": "Start empty",
    "body": "Starting fresh erases only this browser’s encrypted copy.",
    "cancel": "Cancel",
    "unsupported": (
        "This browser can’t run the app in this setup. Nothing was erased. "
        "Try reloading, or use a current browser."
    ),
    "failure": (
        "Starting fresh did not finish. Try again. If it still does not work, "
        "use another browser or device and keep anything you cannot lose."
    ),
    "save": (
        "This browser couldn’t save the latest copy. Your changes are still available in this open tab. "
        "The app keeps trying; keep it open, and export or copy anything you can’t lose before closing."
    ),
    "ready": {
        "careers": "Candidate account",
        "economie": "Private and local-first",
        "hr": "Sign in to Dutiva HR",
        "invest": "Dutiva Invest",
        "library": "Before you add anything",
        "ops": "Sign in to Dutiva Ops",
        "press": "Sign in to Dutiva Press",
        "sentinel": "Sign in to Dutiva Sentinel",
        "wellness": "Member sign-in",
    },
}
FR = {
    "error": "La copie chiffrée de ce navigateur n’a pas pu être ouverte.",
    "start": "Repartir à neuf sur ce navigateur",
    "empty": "Commencer vide",
    "body": "Repartir à neuf efface seulement la copie chiffrée de ce navigateur.",
    "cancel": "Annuler",
    "unsupported": (
        "Ce navigateur ne peut pas exécuter l’application dans cette configuration. "
        "Rien n’a été effacé. Rechargez ou essayez un navigateur actuel."
    ),
    "failure": (
        "Repartir à neuf n’a pas abouti. Réessayez. Si cela ne fonctionne toujours pas, "
        "utilisez un autre navigateur ou appareil et conservez ce que vous ne pouvez pas perdre."
    ),
    "save": (
        "Ce navigateur n’a pas pu enregistrer la dernière copie. Vos changements restent disponibles "
        "dans cet onglet ouvert. L’application continue d’essayer; gardez-le ouvert, puis exportez "
        "ou copiez ce que vous ne pouvez pas perdre avant de le fermer."
    ),
    "ready": {
        "careers": "Compte candidat",
        "economie": "Privé et local d’abord",
        "hr": "Connectez-vous à Dutiva RH",
        "invest": "Dutiva Placements",
        "library": "Avant d’ajouter quoi que ce soit",
        "ops": "Connexion à Dutiva Opérations",
        "press": "Connexion à Dutiva Presse",
        "sentinel": "Connexion à Dutiva Sentinel",
        "wellness": "Connexion membre",
    },
}
BROWSER_COPY = {"chromium": EN, "firefox": FR, "webkit": EN}
BROWSER_LOCALE = {"chromium": "en-CA", "firefox": "fr-CA", "webkit": "en-CA"}
INVALID_BYTES = [1, 2, 3, 4]
# Browser startup and Flutter semantics rendering vary widely in WebKit under
# the full compiled-shell matrix. These bounds classify slow infrastructure as
# a failure only after the same order of time already allowed elsewhere in the
# matrix; they never weaken the exact vault-state assertions.
BROWSER_UI_TIMEOUT = 45000
BROWSER_NAVIGATION_TIMEOUT = 60000


def launch_browser_context(playwright, browser_name, profile, locale):
    return launch_persistent_context(playwright, browser_name, profile, locale=locale)


def goto_page(page, url, wait_until=None):
    options = {"timeout": BROWSER_NAVIGATION_TIMEOUT}
    if wait_until is not None:
        options["wait_until"] = wait_until
    return page.goto(url, **options)


class Handler(SimpleHTTPRequestHandler):
    def end_headers(self):
        if self.server.isolated:
            self.send_header("Cross-Origin-Opener-Policy", "same-origin")
            self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
            self.send_header("Cross-Origin-Resource-Policy", "same-origin")
        super().end_headers()

    def do_GET(self):
        if self.path == "/fixture":
            product = json.dumps(self.server.product)
            body = f"""<!doctype html>
<script src="/app/vault_store.js"></script>
<script>
window.seedDone = dutivaVault({product})
  .save(new Uint8Array({json.dumps(INVALID_BYTES)}))
  .then(() => true);
</script>
""".encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path == "/blank":
            body = b"""<!doctype html>
<script src="/app/vault_store.js"></script>
<script>window.blankReady = true;</script>
"""
            self.send_response(200)
            self.send_header("Content-Type", "text/html")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        super().do_GET()

    def send_error(self, code, message=None, explain=None):
        if code == 404:
            body = (Path(self.server.web_root.name) / "app" / "index.html").read_bytes()
            self.send_response(200)
            self.send_header("Content-Type", "text/html")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        super().send_error(code, message, explain)

    def log_message(self, *_args):
        pass


def serve(product, isolated=True):
    web = ROOT / "apps" / product / "build" / "web"
    if not (web / "index.html").is_file() or not (web / "vault_store.js").is_file():
        raise RuntimeError(f"{product}: release web build is missing; run the matrix build script")
    web_root = tempfile.TemporaryDirectory()
    (Path(web_root.name) / "app").symlink_to(web, target_is_directory=True)
    server = ThreadingHTTPServer(("127.0.0.1", 0), partial(Handler, directory=web_root.name))
    server.web_root = web_root
    server.product = product
    server.isolated = isolated
    thread = Thread(target=server.serve_forever, daemon=True)
    thread.start()
    return server


def stop_server(server):
    server.shutdown()
    server.server_close()
    server.web_root.cleanup()


def key_fingerprint(page, product):
    return page.evaluate(
        """async (name) => {
            const db = await new Promise((resolve, reject) => {
                const open = indexedDB.open('dutiva-' + name, 1);
                open.onupgradeneeded = () => open.result.createObjectStore('keys');
                open.onsuccess = () => resolve(open.result);
                open.onerror = () => reject(open.error);
            });
            try {
                const kept = await new Promise((resolve, reject) => {
                    const tx = db.transaction('keys', 'readonly');
                    const read = tx.objectStore('keys').get('db');
                    read.onsuccess = () => resolve(read.result);
                    read.onerror = () => reject(read.error);
                });
                if (!kept) return null;
                const iv = kept.iv instanceof ArrayBuffer ? new Uint8Array(kept.iv) : kept.iv;
                const data = new Uint8Array(kept.data);
                return [...iv, ...data].map(byte => byte.toString(16).padStart(2, '0')).join('');
            } finally {
                db.close();
            }
        }""",
        product,
    )


def vault_bytes(page, product):
    return page.evaluate(
        "async (name) => { const bytes = await dutivaVault(name).load(); return bytes ? [...bytes] : null; }",
        product,
    )


def vault_summary(page, product):
    return page.evaluate(
        """async (name) => {
            const bytes = await dutivaVault(name).load();
            return bytes ? { length: bytes.length, prefix: [...bytes.slice(0, 16)] } : null;
        }""",
        product,
    )


def vault_hash(page, product):
    return page.evaluate(
        """async (name) => {
            const bytes = await dutivaVault(name).load();
            if (!bytes) return null;
            const digest = await crypto.subtle.digest('SHA-256', bytes);
            return [...new Uint8Array(digest)].map(byte => byte.toString(16).padStart(2, '0')).join('');
        }""",
        product,
    )


def delete_key_record(page, product):
    page.evaluate(
        """async (name) => {
            const db = await new Promise((resolve, reject) => {
                const open = indexedDB.open('dutiva-' + name, 1);
                open.onupgradeneeded = () => open.result.createObjectStore('keys');
                open.onsuccess = () => resolve(open.result);
                open.onerror = () => reject(open.error);
            });
            try {
                await new Promise((resolve, reject) => {
                    const tx = db.transaction('keys', 'readwrite');
                    tx.objectStore('keys').delete('db');
                    tx.oncomplete = () => resolve();
                    tx.onerror = () => reject(tx.error);
                    tx.onabort = () => reject(tx.error);
                });
            } finally {
                db.close();
            }
        }""",
        product,
    )


def write_malformed_key_record(page, product):
    page.evaluate(
        """async (name) => {
            const db = await new Promise((resolve, reject) => {
                const open = indexedDB.open('dutiva-' + name, 1);
                open.onupgradeneeded = () => open.result.createObjectStore('keys');
                open.onsuccess = () => resolve(open.result);
                open.onerror = () => reject(open.error);
            });
            try {
                await new Promise((resolve, reject) => {
                    const tx = db.transaction('keys', 'readwrite');
                    tx.objectStore('keys').put({
                        iv: new Uint8Array(12),
                        data: new Uint8Array(16)
                    }, 'db');
                    tx.oncomplete = () => resolve();
                    tx.onerror = () => reject(tx.error);
                    tx.onabort = () => reject(tx.error);
                });
            } finally {
                db.close();
            }
        }""",
        product,
    )


def remove_vault_file(page, product):
    page.evaluate(
        """async (name) => {
            const dir = await navigator.storage.getDirectory();
            await dir.removeEntry(name + '.vault');
        }""",
        product,
    )


def wait_for_key(page, product, timeout=45):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        try:
            fingerprint = key_fingerprint(page, product)
            if fingerprint is not None:
                return fingerprint
        except Exception:
            pass
        time.sleep(0.2)
    raise AssertionError(f"{product}: no wrapping-key record appeared")


def install_remove_failure(page):
    patched = page.evaluate(
        """(() => {
            const proto = FileSystemDirectoryHandle.prototype;
            window.__dutivaOriginalRemoveEntry = proto.removeEntry;
            Object.defineProperty(proto, 'removeEntry', {
                value: function() {
                    return Promise.reject(new DOMException(
                        'synthetic vault removal failure',
                        'NoModificationAllowedError'
                    ));
                },
                writable: true,
                configurable: true
            });
            return String(proto.removeEntry).includes('synthetic vault removal failure');
        })()"""
    )
    if not patched:
        raise AssertionError("removeEntry failure injection did not install")


def restore_remove_entry(page):
    page.evaluate(
        """Object.defineProperty(FileSystemDirectoryHandle.prototype, 'removeEntry', {
            value: window.__dutivaOriginalRemoveEntry,
            writable: true,
            configurable: true
        })"""
    )


def install_key_delete_failure(page):
    patched = page.evaluate(
        """(() => {
            const proto = IDBObjectStore.prototype;
            window.__dutivaOriginalKeyDelete = proto.delete;
            Object.defineProperty(proto, 'delete', {
                value: function() {
                    throw new DOMException(
                        'synthetic vault key deletion failure',
                        'NoModificationAllowedError'
                    );
                },
                writable: true,
                configurable: true
            });
            return String(proto.delete).includes('synthetic vault key deletion failure');
        })()"""
    )
    if not patched:
        raise AssertionError("IndexedDB key-delete failure injection did not install")


def restore_key_delete(page):
    page.evaluate(
        """Object.defineProperty(IDBObjectStore.prototype, 'delete', {
            value: window.__dutivaOriginalKeyDelete,
            writable: true,
            configurable: true
        })"""
    )


def vault_write_attempts(page):
    return page.evaluate(
        "JSON.parse(sessionStorage.getItem('__dutivaVaultWriteAttempts') || '[]')"
    )


def install_vault_write_failure(context):
    context.add_init_script(
        """
(() => {
    if (!localStorage.getItem('__dutivaVaultWriteFailures')) {
        localStorage.setItem('__dutivaVaultWriteFailures', '1');
    }
    const proto = FileSystemFileHandle.prototype;
    const original = proto.createWritable;
    // WebKit can replace the document while the first forced failure is
    // still being retried. A window array would be empty in the fresh
    // document even though the write happened; session storage is scoped
    // to this tab, so it survives those reloads but starts empty in the
    // reopened tab whose lack of redundant writes the drill asserts.
    const attemptsKey = '__dutivaVaultWriteAttempts';
    proto.createWritable = function(...args) {
        const attempts = JSON.parse(sessionStorage.getItem(attemptsKey) || '[]');
        attempts.push(String(this.name));
        sessionStorage.setItem(attemptsKey, JSON.stringify(attempts));
        if (
            localStorage.getItem('__dutivaVaultWriteFailures') === '1'
            && String(this.name).endsWith('.vault')
        ) {
            return Promise.reject(new DOMException(
                'synthetic vault write failure',
                'NoModificationAllowedError'
            ));
        }
        return original.apply(this, args);
    };
})()
"""
    )


def assert_chromium_accessibility_text(case, page, text):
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
    case.assertTrue(
        any(text in name for name in names),
        [name[:160] for name in names if name][:20],
    )


def wait_for_replacement_vault(page, product, timeout=45):
    deadline = time.monotonic() + timeout
    last = None
    while time.monotonic() < deadline:
        try:
            last = vault_summary(page, product)
            if last is not None and last["length"] > 100:
                return last
        except Exception:
            # The reset reload can replace the execution context while polling.
            pass
        time.sleep(0.2)
    raise AssertionError(f"{product}: no valid replacement vault after confirmed reset; last={last!r}")


def wait_for_changed_vault(page, product, previous_hash, timeout=45):
    deadline = time.monotonic() + timeout
    last = None
    while time.monotonic() < deadline:
        try:
            last = vault_summary(page, product)
            if (
                last is not None
                and last["length"] > 100
                and vault_hash(page, product) != previous_hash
            ):
                return last
        except Exception:
            # The reset reload can replace the execution context while polling.
            pass
        time.sleep(0.2)
    raise AssertionError(f"{product}: no changed replacement vault after confirmed reset; last={last!r}")


def confirm_start_fresh(page, copy):
    page.get_by_role("button", name=copy["start"], exact=True).click()
    page.get_by_text(copy["body"]).wait_for(timeout=BROWSER_UI_TIMEOUT)
    page.get_by_role("button", name=copy["start"], exact=True).last.click()


class CrossProductBrowserRecoveryTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.playwright = sync_playwright().start()
        cls.addClassCleanup(cls.playwright.stop)

    def test_save_failure_warning_retries_in_every_product(self):
        covered = []
        context = None
        profile = None

        def close_current_context():
            if context is not None:
                try:
                    context.close()
                except Exception:
                    pass
            if profile is not None:
                profile.cleanup()

        self.addCleanup(close_current_context)
        for browser_name in ("chromium", "firefox", "webkit"):
            copy = BROWSER_COPY[browser_name]
            with self.subTest(browser=browser_name):
                for product in PRODUCTS:
                    # Products are independent browser namespaces. Reusing one
                    # long-lived WebKit process across eight heavy compiled
                    # shells is harness state that real product use does not
                    # have, and it intermittently stopped even the first HTML
                    # navigation. Give each product its own process/profile;
                    # the reopen inside one product still uses that product's
                    # profile, so durable persistence evidence is unchanged.
                    close_current_context()
                    profile = tempfile.TemporaryDirectory()
                    context = launch_browser_context(
                        self.playwright,
                        browser_name,
                        profile.name,
                        BROWSER_LOCALE[browser_name],
                    )
                    install_vault_write_failure(context)
                    page = context.pages[0] if context.pages else context.new_page()
                    with self.subTest(browser=browser_name, product=product):
                        server = serve(product)
                        try:
                            base = f"http://127.0.0.1:{server.server_port}"
                            goto_page(page, base + "/app/", wait_until="domcontentloaded")
                            if product == "library":
                                # Library offers object-backup restore before a
                                # fresh boot. This drill is the vault keeper's
                                # durable-save retry, so choose an empty local
                                # library first.
                                page.get_by_role(
                                    "button", name=copy["empty"], exact=True
                                ).click()
                            warning = page.locator("flt-semantics").get_by_text(
                                copy["save"], exact=True
                            ).first
                            warning.wait_for(timeout=BROWSER_UI_TIMEOUT)
                            if browser_name == "chromium":
                                assert_chromium_accessibility_text(
                                    self,
                                    page,
                                    "This browser couldn’t save the latest copy.",
                                )
                            attempts = vault_write_attempts(page)
                            self.assertIn(f"{product}.vault", attempts)
                            interrupted = vault_summary(page, product)
                            self.assertTrue(
                                interrupted is None or interrupted["length"] == 0,
                                f"the forced write failure must not leave a partial vault: {interrupted!r}",
                            )

                            page.evaluate(
                                "localStorage.setItem('__dutivaVaultWriteFailures', '0')"
                            )
                            warning.wait_for(state="hidden", timeout=BROWSER_UI_TIMEOUT)
                            saved = wait_for_replacement_vault(page, product)
                            self.assertGreater(saved["length"], 100)
                            self.assertNotEqual(
                                bytes(saved["prefix"]), b"SQLite format 3\x00",
                                "the retried durable vault must be SQLCipher ciphertext, not plaintext SQLite",
                            )
                            saved_hash = vault_hash(page, product)

                            reopened = context.new_page()
                            page.close()
                            page = reopened
                            goto_page(page, base + "/app/", wait_until="domcontentloaded")
                            page.get_by_text(copy["ready"][product]).wait_for(timeout=BROWSER_UI_TIMEOUT)
                            self.assertEqual(
                                vault_hash(page, product),
                                saved_hash,
                                "the retried vault bytes must survive browser tab reopen byte-for-byte",
                            )
                            page.wait_for_timeout(1200)
                            self.assertEqual(
                                vault_write_attempts(page),
                                [],
                                "no unnecessary vault rewrite after tab reopen",
                            )
                            self.assertEqual(
                                page.locator("flt-semantics").get_by_text(
                                    copy["save"], exact=True
                                ).count(),
                                0,
                                "a successful retry must clear the durable-save warning",
                            )
                            self.assertEqual(page.get_by_text(copy["error"]).count(), 0)
                            covered.append((browser_name, product))
                            print(f"browser save retry covered: {browser_name}/{product}")
                        finally:
                            stop_server(server)
        self.assertEqual(len(covered), 3 * len(PRODUCTS))
        print(f"browser save retry coverage count: {len(covered)}")

    @unittest.skipUnless("wellness" in PRODUCTS, "Wellness browser shell was not built in this product shard")
    def test_historical_partial_vault_states_fail_closed(self):
        # Wellness uses exactly the shared vault key named after the product.
        # Library is not a substitute for this generic drill: its product key
        # is derived from the separate `library-items` key, while the vault's
        # own key is only legacy migration input.
        product = "wellness"
        covered = []
        for browser_name in ("chromium", "firefox", "webkit"):
            copy = BROWSER_COPY[browser_name]
            with self.subTest(browser=browser_name, product=product):
                profile = tempfile.TemporaryDirectory()
                self.addCleanup(profile.cleanup)
                contexts = []

                def close_contexts():
                    for context in contexts:
                        try:
                            context.close()
                        except Exception:
                            pass

                self.addCleanup(close_contexts)

                def reopen_context():
                    if contexts:
                        try:
                            contexts[-1].close()
                        except Exception:
                            pass
                    context = launch_browser_context(
                        self.playwright,
                        browser_name,
                        profile.name,
                        BROWSER_LOCALE[browser_name],
                    )
                    contexts.append(context)
                    return context.pages[0] if context.pages else context.new_page()

                page = reopen_context()
                server = serve(product)
                try:
                    base = f"http://127.0.0.1:{server.server_port}"
                    goto_page(page, base + "/app/", wait_until="domcontentloaded")
                    page.get_by_text(copy["ready"][product]).wait_for(timeout=BROWSER_UI_TIMEOUT)
                    initial = wait_for_replacement_vault(page, product)
                    initial_hash = vault_hash(page, product)
                    initial_key = wait_for_key(page, product)
                    self.assertGreater(initial["length"], 100)
                    self.assertNotEqual(
                        bytes(initial["prefix"]), b"SQLite format 3\x00",
                        "the initial vault must be SQLCipher ciphertext, not plaintext SQLite",
                    )

                    # Historical shape: valid ciphertext remains, but its key record is gone.
                    # Key loss is a browser-restart shape; closing the context also keeps
                    # the drill independent of the open window's Web Lock and workers.
                    page = reopen_context()
                    goto_page(page, base + "/blank", wait_until="domcontentloaded")
                    self.assertTrue(page.evaluate("window.blankReady"))
                    delete_key_record(page, product)
                    self.assertIsNone(key_fingerprint(page, product))
                    goto_page(page, base + "/app/", wait_until="domcontentloaded")
                    page.get_by_text(copy["error"]).wait_for(timeout=BROWSER_UI_TIMEOUT)
                    self.assertEqual(
                        vault_hash(page, product),
                        initial_hash,
                        "a valid vault whose key is missing must be preserved byte-for-byte",
                    )
                    replacement_key = key_fingerprint(page, product)
                    self.assertIsNotNone(replacement_key)
                    self.assertNotEqual(replacement_key, initial_key)
                    confirm_start_fresh(page, copy)
                    replacement = wait_for_changed_vault(page, product, initial_hash)
                    self.assertGreater(replacement["length"], 100)
                    page.get_by_text(copy["ready"][product]).wait_for(timeout=BROWSER_UI_TIMEOUT)
                    covered.append((browser_name, "missing-key"))
                    print(f"browser historical partial covered: {browser_name}/missing-key")

                    # Historical shape: a valid key remains, but the vault file is gone.
                    retained_key = wait_for_key(page, product)
                    page = reopen_context()
                    goto_page(page, base + "/blank", wait_until="domcontentloaded")
                    self.assertTrue(page.evaluate("window.blankReady"))
                    remove_vault_file(page, product)
                    self.assertIsNone(vault_bytes(page, product))
                    goto_page(page, base + "/app/", wait_until="domcontentloaded")
                    page.get_by_text(copy["ready"][product]).wait_for(timeout=BROWSER_UI_TIMEOUT)
                    # Whether this shape also needs a non-destructive missing-copy
                    # warning is a product/UX decision outside this drill. It must
                    # never become destructive vault recovery.
                    self.assertEqual(
                        page.get_by_role("button", name=copy["start"], exact=True).count(),
                        0,
                        "a missing vault file alone must not offer destructive recovery",
                    )
                    self.assertEqual(
                        key_fingerprint(page, product),
                        retained_key,
                        "a missing vault file must not rotate or erase the surviving key",
                    )
                    self.assertGreater(wait_for_replacement_vault(page, product)["length"], 100)
                    covered.append((browser_name, "missing-vault"))
                    print(f"browser historical partial covered: {browser_name}/missing-vault")

                    # Historical shape: valid ciphertext remains with a malformed key record.
                    valid_hash = vault_hash(page, product)
                    page = reopen_context()
                    goto_page(page, base + "/blank", wait_until="domcontentloaded")
                    self.assertTrue(page.evaluate("window.blankReady"))
                    write_malformed_key_record(page, product)
                    goto_page(page, base + "/app/", wait_until="domcontentloaded")
                    page.get_by_text(copy["error"]).wait_for(timeout=BROWSER_UI_TIMEOUT)
                    self.assertEqual(
                        vault_hash(page, product),
                        valid_hash,
                        "a valid vault whose key record is malformed must be preserved byte-for-byte",
                    )
                    confirm_start_fresh(page, copy)
                    replacement = wait_for_changed_vault(page, product, valid_hash)
                    self.assertGreater(replacement["length"], 100)
                    page.get_by_text(copy["ready"][product]).wait_for(timeout=BROWSER_UI_TIMEOUT)
                    covered.append((browser_name, "malformed-key"))
                    print(f"browser historical partial covered: {browser_name}/malformed-key")
                finally:
                    stop_server(server)
        self.assertEqual(len(covered), 9)
        print(f"browser historical partial coverage count: {len(covered)}")

    @unittest.skipUnless("library" in PRODUCTS, "Library browser shell was not built in this product shard")
    def test_partial_erasure_retry_recovers(self):
        product = "library"
        covered = []
        for browser_name in ("chromium", "firefox", "webkit"):
            copy = BROWSER_COPY[browser_name]
            with self.subTest(browser=browser_name, product=product):
                profile = tempfile.TemporaryDirectory()
                self.addCleanup(profile.cleanup)
                context = launch_browser_context(
                    self.playwright,
                    browser_name,
                    profile.name,
                    BROWSER_LOCALE[browser_name],
                )
                self.addCleanup(context.close)
                page = context.pages[0] if context.pages else context.new_page()
                server = serve(product)
                try:
                    base = f"http://127.0.0.1:{server.server_port}"
                    goto_page(page, base + "/fixture")
                    self.assertTrue(page.evaluate("window.seedDone"))
                    self.assertEqual(vault_bytes(page, product), INVALID_BYTES)

                    goto_page(page, base + "/app/", wait_until="domcontentloaded")
                    page.get_by_text(copy["error"]).wait_for(timeout=BROWSER_UI_TIMEOUT)
                    original_key = key_fingerprint(page, product)
                    self.assertIsNotNone(original_key)

                    page.get_by_role("button", name=copy["start"], exact=True).click()
                    page.get_by_text(copy["body"]).wait_for(timeout=BROWSER_UI_TIMEOUT)
                    install_key_delete_failure(page)
                    page.get_by_role("button", name=copy["start"], exact=True).last.click()
                    page.locator("flt-semantics").get_by_text(
                        copy["failure"], exact=True
                    ).wait_for(timeout=BROWSER_UI_TIMEOUT)
                    self.assertIsNone(
                        vault_bytes(page, product),
                        "the partial-erasure drill must first remove the vault file",
                    )
                    self.assertEqual(
                        key_fingerprint(page, product),
                        original_key,
                        "a failed key deletion must preserve the wrapping-key record",
                    )
                    restore_key_delete(page)

                    page.get_by_role("button", name=copy["start"], exact=True).click()
                    page.get_by_text(copy["body"]).wait_for(timeout=BROWSER_UI_TIMEOUT)
                    page.get_by_role("button", name=copy["start"], exact=True).last.click()
                    replacement = wait_for_replacement_vault(page, product)
                    self.assertGreater(replacement["length"], 100)
                    self.assertNotEqual(
                        bytes(replacement["prefix"]), b"SQLite format 3\x00",
                        "the retried recovery vault must be SQLCipher ciphertext, not plaintext SQLite",
                    )
                    self.assertNotEqual(key_fingerprint(page, product), original_key)
                    self.assertEqual(page.get_by_text(copy["error"]).count(), 0)
                    page.get_by_text(copy["ready"][product]).wait_for(timeout=BROWSER_UI_TIMEOUT)
                    covered.append((browser_name, product))
                    print(f"browser partial erasure covered: {browser_name}/{product}")
                finally:
                    stop_server(server)
        self.assertEqual(len(covered), 3)
        print(f"browser partial erasure coverage count: {len(covered)}")

    def test_missing_isolation_never_offers_vault_recovery(self):
        covered = []
        for browser_name in ("chromium", "firefox", "webkit"):
            copy = BROWSER_COPY[browser_name]
            with self.subTest(browser=browser_name):
                profile = tempfile.TemporaryDirectory()
                self.addCleanup(profile.cleanup)
                context = launch_browser_context(
                    self.playwright,
                    browser_name,
                    profile.name,
                    BROWSER_LOCALE[browser_name],
                )
                self.addCleanup(context.close)
                page = context.pages[0] if context.pages else context.new_page()
                for product in PRODUCTS:
                    with self.subTest(browser=browser_name, product=product):
                        server = serve(product, isolated=False)
                        try:
                            base = f"http://127.0.0.1:{server.server_port}"
                            goto_page(page, base + "/app/", wait_until="domcontentloaded")
                            self.assertNotEqual(page.evaluate("window.crossOriginIsolated"), True)
                            page.get_by_text(copy["unsupported"], exact=True).wait_for(timeout=BROWSER_UI_TIMEOUT)
                            self.assertEqual(
                                page.get_by_role("button", name=copy["start"], exact=True).count(),
                                0,
                                "unsupported browser setup must not offer destructive vault recovery",
                            )
                            covered.append((browser_name, product))
                            print(f"browser unsupported setup covered: {browser_name}/{product}")
                        finally:
                            stop_server(server)
        self.assertEqual(len(covered), 3 * len(PRODUCTS))
        print(f"browser unsupported setup coverage count: {len(covered)}")

    def test_confirmed_recovery_replaces_unreadable_vault(self):
        covered = []
        for browser_name in ("chromium", "firefox", "webkit"):
            copy = BROWSER_COPY[browser_name]
            with self.subTest(browser=browser_name):
                profile = tempfile.TemporaryDirectory()
                self.addCleanup(profile.cleanup)
                context = launch_browser_context(
                    self.playwright,
                    browser_name,
                    profile.name,
                    BROWSER_LOCALE[browser_name],
                )
                self.addCleanup(context.close)
                page = context.pages[0] if context.pages else context.new_page()
                for product in PRODUCTS:
                    with self.subTest(browser=browser_name, product=product):
                        server = serve(product)
                        try:
                            base = f"http://127.0.0.1:{server.server_port}"
                            goto_page(page, base + "/fixture")
                            self.assertTrue(page.evaluate("window.seedDone"))
                            self.assertEqual(vault_bytes(page, product), INVALID_BYTES)

                            goto_page(page, base + "/app/", wait_until="domcontentloaded")
                            page.get_by_text(copy["error"]).wait_for(timeout=BROWSER_UI_TIMEOUT)
                            original_key = key_fingerprint(page, product)
                            self.assertIsNotNone(original_key)

                            page.get_by_role("button", name=copy["start"], exact=True).click()
                            page.get_by_text(copy["body"]).wait_for(timeout=BROWSER_UI_TIMEOUT)
                            page.get_by_role("button", name=copy["cancel"], exact=True).click()
                            page.wait_for_timeout(300)
                            self.assertEqual(
                                vault_bytes(page, product),
                                INVALID_BYTES,
                                "cancelling recovery must preserve the unreadable bytes",
                            )
                            self.assertEqual(
                                key_fingerprint(page, product),
                                original_key,
                                "cancelling recovery must preserve the wrapping-key record",
                            )

                            page.get_by_role("button", name=copy["start"], exact=True).click()
                            page.get_by_text(copy["body"]).wait_for(timeout=BROWSER_UI_TIMEOUT)
                            install_remove_failure(page)
                            page.get_by_role("button", name=copy["start"], exact=True).last.click()
                            page.locator("flt-semantics").get_by_text(
                                copy["failure"], exact=True
                            ).wait_for(timeout=BROWSER_UI_TIMEOUT)
                            self.assertEqual(
                                vault_bytes(page, product),
                                INVALID_BYTES,
                                "a failed erasure must preserve the unreadable bytes",
                            )
                            self.assertEqual(
                                key_fingerprint(page, product),
                                original_key,
                                "a failed erasure must preserve the wrapping-key record",
                            )
                            restore_remove_entry(page)

                            page.get_by_role("button", name=copy["start"], exact=True).click()
                            page.get_by_text(copy["body"]).wait_for(timeout=BROWSER_UI_TIMEOUT)
                            page.get_by_role("button", name=copy["start"], exact=True).last.click()
                            replacement = wait_for_replacement_vault(page, product)
                            self.assertGreater(replacement["length"], 100)
                            self.assertNotEqual(
                                bytes(replacement["prefix"]), b"SQLite format 3\x00",
                                "the replacement vault must be SQLCipher ciphertext, not plaintext SQLite",
                            )
                            self.assertNotEqual(key_fingerprint(page, product), original_key)
                            self.assertEqual(page.get_by_text(copy["error"]).count(), 0)
                            page.get_by_text(copy["ready"][product]).wait_for(timeout=BROWSER_UI_TIMEOUT)
                            covered.append((browser_name, product))
                            print(f"browser recovery covered: {browser_name}/{product}")
                        finally:
                            stop_server(server)
        self.assertEqual(len(covered), 3 * len(PRODUCTS))
        print(f"browser recovery coverage count: {len(covered)}")


if __name__ == "__main__":
    unittest.main()
