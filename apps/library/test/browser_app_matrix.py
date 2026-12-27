"""Library browser runtime, localization and accessibility matrix.

Run with Python Playwright and its browser binaries installed after
`tool/build_web_core.sh library` and then
`flutter build web --release --wasm --no-web-resources-cdn --base-href /app/`
in `apps/library` (the production web build shape), with Python
Playwright 1.66.1 or newer. The web core is not a checked-in artifact: a stale
one is a harness/build mismatch, not product evidence. 1.65.x Firefox automation
fires a spurious file chooser cancel before change; that harness defect is not
product evidence:
  python3 apps/library/test/browser_app_matrix.py

The isolated server carries the same cross-origin isolation headers as the
reviewed Vercel deployment shape. The plain server deliberately omits them:
that misconfiguration must fail closed without offering destructive vault
recovery. Persistent profiles are used because OPFS is the browser-shaped
storage surface Library uses; WebKit's ephemeral profile is not.
"""

from functools import partial
from importlib.metadata import version as package_version
from http.server import BaseHTTPRequestHandler, SimpleHTTPRequestHandler, ThreadingHTTPServer
import re
import ssl
import subprocess
import tempfile
import time
from pathlib import Path
from threading import Thread
import unittest
from urllib.parse import parse_qs, unquote, urlparse
from xml.sax.saxutils import escape as xml_escape
import sys

from playwright.sync_api import sync_playwright

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tool"))
from browser_test_support import launch_persistent_context


def require_playwright():
    parts = tuple(int(piece) for piece in package_version("playwright").split(".")[:3])
    if parts < (1, 66, 1):
        raise RuntimeError(
            "Playwright 1.66.1 or newer is required; 1.65.x Firefox automation "
            "fires a spurious filechooser cancel before change"
        )


ROOT = Path(__file__).resolve().parents[1]
WEB = ROOT / "build" / "web"
PLAINTEXT = "library plaintext probe marker"
FIXTURE_NAME = "library-fixture.txt"
FIXTURE_TITLE = "library-fixture"
VAULT_SAVE_WARNING = (
    "This browser couldn’t save the latest copy. Your changes are still available in this "
    "open tab. The app keeps trying; keep it open, and export or copy anything you can’t "
    "lose before closing."
)
VAULT_NOT_OPENED = (
    "This browser’s encrypted copy couldn’t be opened. If reloading doesn’t open it, "
    "you can start fresh. Anything not yet sent to the server, or kept only on this device, "
    "will be lost."
)
START_FRESH = "Start fresh on this browser"
START_FRESH_BODY = (
    "Starting fresh erases only this browser’s encrypted copy. Anything that has not reached "
    "the product’s server, or is kept only on this device, will be lost. You can then sign in "
    "or use the app again."
)
BROWSERS = ("chromium", "firefox", "webkit")


class Handler(SimpleHTTPRequestHandler):
    def end_headers(self):
        if getattr(self.server, "isolated", False):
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


def serve(isolated):
    # Deployment serves the build below /app/, and the production base href
    # makes asset addresses absolute below that path. Put the build behind an
    # app symlink rather than testing a flatter root-only shape.
    web_root = tempfile.TemporaryDirectory()
    (Path(web_root.name) / "app").symlink_to(WEB, target_is_directory=True)
    server = ThreadingHTTPServer(
        ("127.0.0.1", 0), partial(Handler, directory=web_root.name)
    )
    server.web_root = web_root
    server.isolated = isolated
    thread = Thread(target=server.serve_forever, daemon=True)
    thread.start()
    return server


def stop_server(server):
    server.shutdown()
    server.server_close()
    server.web_root.cleanup()


class OwnS3Handler(BaseHTTPRequestHandler):
    """A small in-memory S3-shaped fixture for the browser's real fetch path.

    It deliberately does not mint or verify credentials: the product core signs
    requests; this fixture exists to prove browser fetch/CORS behavior and the
    exact objects published. Real-provider signature validation is a separate
    gate.
    """

    def log_message(self, *_args):
        pass

    def end_headers(self):
        self.send_header("Access-Control-Allow-Origin", "*")
        super().end_headers()

    def do_OPTIONS(self):
        self.send_response(204)
        self.send_header(
            "Access-Control-Allow-Headers",
            "authorization, range, x-amz-date, x-amz-content-sha256",
        )
        self.send_header("Access-Control-Allow-Methods", "GET, PUT, DELETE, OPTIONS")
        self.send_header("Access-Control-Max-Age", "600")
        self.send_header("Content-Length", "0")
        self.end_headers()

    def _key(self):
        parsed = urlparse(self.path)
        parts = parsed.path.split("/", 2)
        if len(parts) < 2 or parts[1] != self.server.bucket:
            return None, parsed
        key = unquote(parts[2]) if len(parts) == 3 else ""
        return key, parsed

    def _send_empty(self, status):
        self.send_response(status)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def do_PUT(self):
        key, _parsed = self._key()
        length = int(self.headers.get("Content-Length", "0"))
        body = self.rfile.read(length)
        if key is None or not key or not self.headers.get("Authorization", "").startswith(
            "AWS4-HMAC-SHA256 "
        ):
            self._send_empty(403)
            return
        self.server.objects[key] = body
        self._send_empty(200)

    def do_DELETE(self):
        key, _parsed = self._key()
        if key is None or not self.headers.get("Authorization", "").startswith(
            "AWS4-HMAC-SHA256 "
        ):
            self._send_empty(403)
            return
        if key in self.server.objects:
            del self.server.objects[key]
        self._send_empty(204)

    def do_GET(self):
        key, parsed = self._key()
        if key is None or not self.headers.get("Authorization", "").startswith(
            "AWS4-HMAC-SHA256 "
        ):
            self._send_empty(403)
            return
        query = parse_qs(parsed.query)
        if key == "" and query.get("list-type") == ["2"]:
            prefix = query.get("prefix", [""])[0]
            keys = sorted(k for k in self.server.objects if k.startswith(prefix))
            max_keys = int(query.get("max-keys", ["1000"])[0])
            keys = keys[:max_keys]
            body = (
                '<?xml version="1.0" encoding="UTF-8"?>'
                "<ListBucketResult>"
                + "".join(f"<Contents><Key>{xml_escape(k)}</Key></Contents>" for k in keys)
                + "</ListBucketResult>"
            ).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/xml")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if key not in self.server.objects:
            self._send_empty(404)
            return
        body = self.server.objects[key]
        range_header = self.headers.get("Range", "")
        if range_header.startswith("bytes="):
            start = int(range_header[6:].split("-", 1)[0])
            body = body[start:]
        self.send_response(200)
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def serve_own_s3():
    tls_dir = tempfile.TemporaryDirectory()
    key_path = Path(tls_dir.name) / "key.pem"
    cert_path = Path(tls_dir.name) / "cert.pem"
    subprocess.run(
        [
            "openssl",
            "req",
            "-x509",
            "-newkey",
            "rsa:2048",
            "-nodes",
            "-keyout",
            str(key_path),
            "-out",
            str(cert_path),
            "-days",
            "1",
            "-subj",
            "/CN=127.0.0.1",
            "-addext",
            "subjectAltName=IP:127.0.0.1",
        ],
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    server = ThreadingHTTPServer(("127.0.0.1", 0), OwnS3Handler)
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(cert_path, key_path)
    server.socket = context.wrap_socket(server.socket, server_side=True)
    server.bucket = "shelf"
    server.objects = {}
    server.tls_dir = tls_dir
    thread = Thread(target=server.serve_forever, daemon=True)
    thread.start()
    return server


def stop_own_s3(server):
    server.shutdown()
    server.server_close()
    server.tls_dir.cleanup()


def fill_field(page, label, text):
    # Flutter web's editable input is the reliable target; the semantic
    # textbox is a separate accessibility node and clicking it can race the
    # hidden-input focus handoff.
    field = page.locator(f'input[aria-label="{label}"], textarea[aria-label="{label}"]')
    field.wait_for(state="attached", timeout=10000)
    field.click()
    # Flutter swaps its hidden editing input after the click; typing at
    # once can lose the first key event to the previous field.
    page.wait_for_timeout(150)
    page.keyboard.type(text, delay=5)


def recovery_code_from_page(page, timeout=10):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        match = re.search(r"DLR1(?:-[A-Z2-7]{5})+", page.locator("body").inner_text())
        if match:
            return match.group(0)
        time.sleep(0.2)
    return None


def semantic_button(page, name):
    button = page.get_by_role("button", name=name, exact=True)
    return button


def wait_for_button(page, name, timeout=45000):
    button = semantic_button(page, name)
    button.wait_for(state="visible", timeout=timeout)
    return button


def opfs_scan(page):
    return page.evaluate(
        """async (marker) => {
            const root = await navigator.storage.getDirectory();
            const needle = [...new TextEncoder().encode(marker)];
            const contains = (bytes) => {
                outer: for (let at = 0; at + needle.length <= bytes.length; at++) {
                    for (let i = 0; i < needle.length; i++) {
                        if (bytes[at + i] !== needle[i]) continue outer;
                    }
                    return true;
                }
                return false;
            };
            async function walk(dir, path) {
                const out = [];
                for await (const [name, handle] of dir.entries()) {
                    const next = `${path}/${name}`;
                    if (handle.kind === 'directory') {
                        out.push(...await walk(handle, next));
                    } else {
                        const file = await handle.getFile();
                        const bytes = new Uint8Array(await file.arrayBuffer());
                        out.push({ path: next, size: file.size, plaintext: contains(bytes) });
                    }
                }
                return out;
            }
            return walk(root, '');
        }""",
        PLAINTEXT,
    )


def assert_first_party_resources(case, page, url):
    resources = page.evaluate(
        "performance.getEntriesByType('resource').map((entry) => entry.name)"
    )
    origin = f"{urlparse(url).scheme}://{urlparse(url).netloc}"
    external = [
        resource
        for resource in resources
        if resource.startswith("http") and not resource.startswith(origin)
    ]
    case.assertEqual(external, [], "browser runtime must not fetch third-party resources")


def wait_for_browser_frames(page, count):
    page.evaluate(
        """(frames) => new Promise((resolve) => {
            let remaining = frames;
            const step = () => {
                remaining -= 1;
                if (remaining <= 0) {
                    resolve();
                } else {
                    requestAnimationFrame(step);
                }
            };
            requestAnimationFrame(step);
        })""",
        count,
    )


def assert_chromium_keyboard_copy_text(case, page, text):
    locator = page.get_by_text(text)
    box = locator.bounding_box()
    case.assertIsNotNone(box)
    page.evaluate("navigator.clipboard.writeText('')")
    page.mouse.click(box["x"] + box["width"] / 2, box["y"] + box["height"] / 2)
    # Focus and selection are Flutter input/frame work. Wait for committed
    # browser frames rather than a fixed wall-clock burst, then copy once;
    # the clipboard poll below only observes the asynchronously published
    # clipboard write. It is not a retry of the user's keyboard action.
    wait_for_browser_frames(page, 2)
    page.keyboard.press("Control+a")
    wait_for_browser_frames(page, 3)
    page.keyboard.press("Control+c")
    page.wait_for_function(
        "expected => navigator.clipboard.readText().then((copied) => copied === expected)",
        arg=text + "\n",
        timeout=5000,
    )
    case.assertEqual(page.evaluate("navigator.clipboard.readText()"), text + "\n")


def assert_chromium_pointer_copy_text(case, page, text):
    locator = page.get_by_text(text)
    previous = None
    box = None
    for _ in range(20):
        box = locator.bounding_box()
        case.assertIsNotNone(box)
        if previous is not None and all(
            abs(box[key] - previous[key]) < 0.25 for key in ("x", "y", "width", "height")
        ):
            break
        previous = box
        page.wait_for_timeout(100)
    else:
        case.fail("plaintext semantics box did not settle before the pointer-copy drill")

    page.evaluate("navigator.clipboard.writeText('')")
    # Flutter's browser semantics box is vertically taller than the painted
    # glyph line. Aim at the glyph line itself: starting in the box's padded
    # centre can focus the selection surface without selecting text.
    y = box["y"] + min(12, box["height"] / 2)
    start_x = box["x"] + 1
    end_x = box["x"] + box["width"] - 1
    page.mouse.move(start_x, y)
    page.mouse.down()
    for step in range(1, 17):
        page.mouse.move(start_x + (end_x - start_x) * step / 16, y)
        page.wait_for_timeout(20)
    page.mouse.up()
    page.wait_for_timeout(300)
    page.keyboard.press("Control+c")
    page.wait_for_timeout(250)
    case.assertEqual(page.evaluate("navigator.clipboard.readText()"), text)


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


class LibraryBrowserMatrixTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        require_playwright()
        if not (WEB / "index.html").exists():
            raise unittest.SkipTest("build apps/library for the web first")
        source_wasm = ROOT / "web" / "pkg" / "dutiva_bridge_bg.wasm"
        built_wasm = WEB / "pkg" / "dutiva_bridge_bg.wasm"
        if not source_wasm.exists() or not built_wasm.exists():
            raise unittest.SkipTest("run tool/build_web_core.sh library, then the web build")
        if source_wasm.read_bytes() != built_wasm.read_bytes():
            raise RuntimeError("build/web has a stale web core; rerun the Library web build")
        bridge_sources = [
            *list((ROOT.parent.parent / "core" / "dutiva-core" / "src").rglob("*.rs")),
            *list((ROOT.parent.parent / "packages" / "dutiva_bridge" / "rust" / "src").rglob("*.rs")),
        ]
        newest_source = max(path.stat().st_mtime for path in bridge_sources)
        if source_wasm.stat().st_mtime < newest_source:
            raise RuntimeError("web/pkg has a stale web core; rerun tool/build_web_core.sh library")
        cls.plain_server = serve(False)
        cls.isolated_server = serve(True)
        cls.addClassCleanup(stop_server, cls.plain_server)
        cls.addClassCleanup(stop_server, cls.isolated_server)
        cls.plain_url = f"http://localhost:{cls.plain_server.server_port}/app/"
        cls.isolated_url = f"http://localhost:{cls.isolated_server.server_port}/app/"
        cls.playwright = sync_playwright().start()
        cls.addClassCleanup(cls.playwright.stop)

    def open_page(
        self, browser_name, url, *, locale="en-CA", profile=None, ignore_https_errors=False
    ):
        profile = profile or tempfile.TemporaryDirectory()
        permissions = (
            ["clipboard-read", "clipboard-write"] if browser_name == "chromium" else []
        )
        context = launch_persistent_context(
            self.playwright,
            browser_name,
            profile.name,
            headless=True,
            locale=locale,
            viewport={"width": 1280, "height": 720},
            permissions=permissions,
            ignore_https_errors=ignore_https_errors,
        )
        page = context.pages[0] if context.pages else context.new_page()
        page.goto(url, wait_until="domcontentloaded", timeout=60000)
        return profile, context, page

    def test_missing_isolation_never_offers_destructive_vault_recovery(self):
        for browser_name in BROWSERS:
            with self.subTest(browser=browser_name):
                profile, context, page = self.open_page(browser_name, self.plain_url)
                self.addCleanup(context.close)
                self.addCleanup(profile.cleanup)
                self.assertNotEqual(page.evaluate("window.crossOriginIsolated"), True)
                page.get_by_text("This browser can’t run the app in this setup.").wait_for(
                    timeout=45000
                )
                self.assertIn("Nothing was erased.", page.locator("body").inner_text())
                self.assertEqual(
                    page.get_by_role("button", name="Start fresh on this browser").count(),
                    0,
                )

    def test_key_flow_import_reload_and_opfs_ciphertext_matrix(self):
        for browser_name in BROWSERS:
            with self.subTest(browser=browser_name):
                profile = tempfile.TemporaryDirectory()
                self.addCleanup(profile.cleanup)
                fixture_dir = tempfile.TemporaryDirectory()
                self.addCleanup(fixture_dir.cleanup)
                fixture_path = Path(fixture_dir.name) / FIXTURE_NAME
                fixture_path.write_bytes((PLAINTEXT + "\n").encode())

                profile, context, page = self.open_page(
                    browser_name, self.isolated_url, profile=profile
                )
                wait_for_button(page, "Start empty").click()
                understand = wait_for_button(page, "I understand")
                assert_first_party_resources(self, page, self.isolated_url)
                self.assertEqual(understand.get_attribute("tabindex"), "0")
                understand.focus()
                page.keyboard.press("Enter")

                page.get_by_text("Recovery code", exact=True).wait_for(timeout=10000)
                copy = semantic_button(page, "Copy")
                self.assertEqual(copy.count(), 1)
                if browser_name == "chromium":
                    copy.click()
                    recovery_code = page.evaluate("navigator.clipboard.readText()")
                    self.assertTrue(recovery_code.startswith("DLR1-"), recovery_code)
                    page.get_by_text(recovery_code, exact=True).wait_for(timeout=5000)
                    assert_chromium_accessibility_text(self, page, recovery_code)
                close = semantic_button(page, "Close")
                self.assertEqual(close.get_attribute("tabindex"), "0")
                close.click()

                add = wait_for_button(page, "Add files")
                self.assertEqual(add.get_attribute("tabindex"), "0")
                with page.expect_file_chooser(timeout=10000) as chooser_info:
                    add.click()
                chooser_info.value.set_files(str(fixture_path))
                page.get_by_text(FIXTURE_TITLE).wait_for(timeout=45000)

                # The first assistant question is consent, not a bypass. Its
                # answer is also a small vault write, so use it to prove the
                # durable-save failure path: make only library.vault's OPFS
                # write fail, require the persistent warning in browser
                # semantics, then restore writes and require the retry to
                # clear it. After reload, the question must stay answered;
                # otherwise the visible recovery would not have been durable.
                manual = page.get_by_role("button", name=re.compile("^Just let me work"))
                manual.first.wait_for(timeout=10000)
                page.wait_for_timeout(2500)
                page.evaluate(
                    """(() => {
                        const proto = FileSystemFileHandle.prototype;
                        window.__dutivaOriginalCreateWritable = proto.createWritable;
                        window.__vaultWriteAttempts = [];
                        proto.createWritable = function() {
                            window.__vaultWriteAttempts.push(String(this.name));
                            if (this.name === 'library.vault') {
                                return Promise.reject(new DOMException(
                                    'synthetic vault write failure',
                                    'NoModificationAllowedError'
                                ));
                            }
                            return window.__dutivaOriginalCreateWritable.call(this);
                        };
                    })()"""
                )
                manual.first.click()
                # Flutter also mirrors a live-region announcement outside the
                # persistent semantics tree. Scope the locator so this proves
                # the persistent strip, not only the one-time announcement.
                warning = page.locator("flt-semantics").get_by_text(VAULT_SAVE_WARNING, exact=True)
                warning.wait_for(timeout=10000)
                self.assertIn(
                    "library.vault",
                    page.evaluate("window.__vaultWriteAttempts"),
                )
                if browser_name == "chromium":
                    assert_chromium_accessibility_text(
                        self, page, "This browser couldn’t save the latest copy."
                    )
                page.evaluate(
                    """Object.defineProperty(FileSystemFileHandle.prototype, 'createWritable', {
                        value: window.__dutivaOriginalCreateWritable,
                        writable: true,
                        configurable: true
                    })"""
                )
                warning.wait_for(state="hidden", timeout=10000)

                entries = opfs_scan(page)
                self.assertTrue(any(row["path"] == "/library.vault" for row in entries))
                self.assertTrue(
                    any(row["path"].startswith("/library/") and row["path"].endswith(".chunk") for row in entries),
                    entries,
                )
                self.assertFalse(any(row["plaintext"] for row in entries), entries)

                # Opening decrypts in memory for the viewer; it must not write
                # the plaintext back into OPFS.
                page.get_by_role(
                    "button", name=re.compile(f"^{re.escape(FIXTURE_TITLE)},")
                ).click()
                # Flutter merges each fact row into one semantic text group
                # (`Size` + its value); requiring a standalone exact node would
                # test the harness's DOM shape, not whether the value is exposed.
                page.get_by_text("Size 31 B").wait_for(timeout=10000)
                if browser_name == "chromium":
                    assert_chromium_accessibility_text(self, page, "31 B")
                open_button = wait_for_button(page, "Open")
                open_button.click()
                # Wait for the details route's semantics to leave before using
                # the viewer's: Flutter publishes semantics ahead of the route
                # transition, so text alone is not proof the viewer opened.
                open_button.wait_for(state="hidden", timeout=15000)
                page.get_by_text(PLAINTEXT).wait_for(timeout=15000)
                if browser_name == "chromium":
                    assert_chromium_accessibility_text(self, page, PLAINTEXT)
                    assert_chromium_keyboard_copy_text(self, page, PLAINTEXT)
                    assert_chromium_pointer_copy_text(self, page, PLAINTEXT)
                entries = opfs_scan(page)
                self.assertFalse(any(row["plaintext"] for row in entries), entries)

                # Let the browser vault keeper publish the metadata snapshot,
                # then close and reopen the same persistent profile. Abrupt
                # process termination is a separate durability drill, not this
                # acceptance check.
                page.wait_for_timeout(2500)
                context.close()
                _, context, page = self.open_page(
                    browser_name, self.isolated_url, profile=profile
                )
                page.get_by_text(FIXTURE_TITLE).wait_for(timeout=45000)
                self.assertEqual(semantic_button(page, "I understand").count(), 0)
                self.assertEqual(
                    page.get_by_role("button", name=re.compile("^Just let me work")).count(),
                    0,
                    "the retried vault write must durably keep the assistant choice",
                )
                entries = opfs_scan(page)
                self.assertFalse(any(row["plaintext"] for row in entries), entries)
                context.close()


    def test_browser_backup_publication_matrix(self):
        # The fixture's certificate is self-signed, so the browser context ignores
        # trust errors. This proves fetch/CORS/object behavior in the release web
        # app; public certificate-chain validation belongs to provider evidence.
        backup_url = self.isolated_url.replace("localhost", "127.0.0.1")
        for browser_name in BROWSERS:
            with self.subTest(browser=browser_name):
                own = serve_own_s3()
                self.addCleanup(stop_own_s3, own)
                endpoint = f"https://127.0.0.1:{own.server_port}"
                profile = tempfile.TemporaryDirectory()
                self.addCleanup(profile.cleanup)
                fixture_dir = tempfile.TemporaryDirectory()
                self.addCleanup(fixture_dir.cleanup)
                fixture_path = Path(fixture_dir.name) / FIXTURE_NAME
                fixture_path.write_bytes((PLAINTEXT + "\n").encode())

                _profile, context, page = self.open_page(
                    browser_name, backup_url, profile=profile, ignore_https_errors=True
                )
                self.addCleanup(context.close)
                wait_for_button(page, "Start empty").click()
                wait_for_button(page, "I understand").click()
                page.get_by_text("Recovery code", exact=True).wait_for(timeout=10000)
                recovery_code = recovery_code_from_page(page)
                self.assertIsNotNone(recovery_code)
                semantic_button(page, "Close").click()

                with page.expect_file_chooser(timeout=10000) as chooser_info:
                    wait_for_button(page, "Add files").click()
                chooser_info.value.set_files(str(fixture_path))
                manual = page.get_by_role("button", name=re.compile("^Just let me work"))
                manual.first.wait_for(timeout=45000)
                manual.first.click()
                page.get_by_role(
                    "button", name=re.compile(f"^{re.escape(FIXTURE_TITLE)},")
                ).wait_for(timeout=45000)

                page.keyboard.press("Alt+4")
                own_tile = page.get_by_role("button", name=re.compile("^Your own storage"))
                own_tile.wait_for(state="visible", timeout=10000)
                own_tile.click()
                fill_field(page, "Server address", endpoint)
                fill_field(page, "Bucket", "shelf")
                fill_field(page, "Access key", "browser-test")
                fill_field(page, "Secret key", "browser-secret")
                page.get_by_role("button", name="Save", exact=True).click()
                page.get_by_text("Saved", exact=True).first.wait_for(timeout=10000)

                page.get_by_role("button", name="Back", exact=True).first.click()
                backup_tile = page.get_by_role("button", name=re.compile("^Backup"))
                backup_tile.wait_for(state="visible", timeout=10000)
                backup_tile.click()
                wait_for_button(page, "Back up now").click()

                deadline = time.monotonic() + 60
                manifests = []
                while time.monotonic() < deadline:
                    manifests = [
                        key
                        for key in own.objects
                        if "/backups/" in key and key.endswith("/manifest")
                    ]
                    if manifests:
                        break
                    time.sleep(0.2)
                self.assertEqual(len(manifests), 1, sorted(own.objects))
                root = manifests[0][: -len("manifest")]
                keys = sorted(own.objects)
                self.assertTrue(any(key == root + "vault/00000000" for key in keys), keys)
                self.assertTrue(
                    any(
                        key.startswith(root + "files/")
                        and key.endswith("/00000000")
                        and (".shelf/" in key or ".chunk/" in key)
                        for key in keys
                    ),
                    keys,
                )
                marker = PLAINTEXT.encode()
                self.assertFalse(any(marker in body for body in own.objects.values()))
                page.get_by_text("Backup complete.", exact=True).first.wait_for(timeout=10000)

                # Closing and reopening the same browser profile must reopen
                # the same browser vault and list the completed backup from
                # object storage, not only from memory.
                page.evaluate("async () => await dutivaVaultFlush()")
                context.close()
                _profile, context, page = self.open_page(
                    browser_name, backup_url, profile=profile, ignore_https_errors=True
                )
                page.get_by_text(FIXTURE_TITLE).wait_for(timeout=45000)
                page.keyboard.press("Alt+4")
                backup_tile = page.get_by_role("button", name=re.compile("^Backup"))
                backup_tile.wait_for(state="visible", timeout=10000)
                backup_tile.click()
                # Backup ids carry the job's start time, while a manifest shows
                # its finish time. They can cross a second boundary; one listed
                # localized timestamp is the evidence needed here because the
                # fixture above already proved exactly one manifest exists.
                page.get_by_text(
                    re.compile(r"\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}")
                ).wait_for(timeout=45000)

                # A replacement browser profile has no vault. It must offer
                # restore before the first boot, publish external ciphertext
                # before the vault, replace the item key inside the vault
                # window lock, and then open the restored library. The first
                # run's recovery-code dialog is itself evidence the key and
                # vault belong together.
                context.close()
                restore_profile = tempfile.TemporaryDirectory()
                self.addCleanup(restore_profile.cleanup)
                _profile, restore_context, restore_page = self.open_page(
                    browser_name, backup_url, profile=restore_profile, ignore_https_errors=True
                )
                self.addCleanup(restore_context.close)
                wait_for_button(restore_page, "Restore a backup").click()
                fill_field(restore_page, "Recovery code", recovery_code)
                fill_field(restore_page, "Server address", endpoint)
                fill_field(restore_page, "Bucket", "shelf")
                fill_field(restore_page, "Access key", "browser-test")
                fill_field(restore_page, "Secret key", "browser-secret")
                restore_page.get_by_role("button", name="Find backups", exact=True).click()
                choice = restore_page.get_by_role("radio").first
                choice.wait_for(state="visible", timeout=45000)
                choice.click()
                restore_page.get_by_role(
                    "button", name="Restore this backup", exact=True
                ).click()

                wait_for_button(restore_page, "I understand").click()
                restore_page.get_by_text("Recovery code", exact=True).wait_for(timeout=10000)
                restored_recovery = recovery_code_from_page(restore_page)
                self.assertIsNotNone(restored_recovery)
                self.assertEqual(restored_recovery, recovery_code)
                semantic_button(restore_page, "Close").click()

                item = restore_page.get_by_role(
                    "button", name=re.compile(f"^{re.escape(FIXTURE_TITLE)},")
                )
                item.wait_for(state="visible", timeout=45000)
                item.click()
                open_button = wait_for_button(restore_page, "Open")
                open_button.click()
                restore_page.get_by_text(PLAINTEXT).wait_for(timeout=15000)
                entries = opfs_scan(restore_page)
                self.assertFalse(any(row["plaintext"] for row in entries), entries)

                # Operational object-storage credentials are scrubbed from
                # the backup. The restored browser vault opens its storage
                # form empty rather than silently restoring that secret bundle.
                restore_page.keyboard.press("Alt+4")
                own_tile = restore_page.get_by_role(
                    "button", name=re.compile("^Your own storage")
                )
                own_tile.wait_for(state="visible", timeout=10000)
                own_tile.click()
                # Flutter's browser semantics input does not expose an initial
                # controller value until that field receives focus. Focus each
                # field before reading it. The non-secret location returns with
                # the library; the credential fields are the scrubbed secrets.
                expected_values = {
                    "Server address": endpoint,
                    "Bucket": "shelf",
                    "Access key": "",
                    "Secret key": "",
                }
                for label, expected in expected_values.items():
                    field = restore_page.locator(f'input[aria-label="{label}"]')
                    field.wait_for(state="attached", timeout=10000)
                    field.click()
                    restore_page.wait_for_timeout(150)
                    self.assertEqual(field.evaluate("e => e.value"), expected, label)

    def test_unreadable_vault_recovery_requires_confirmation_and_is_accessible(self):
        for browser_name in BROWSERS:
            with self.subTest(browser=browser_name):
                profile = tempfile.TemporaryDirectory()
                self.addCleanup(profile.cleanup)
                profile, context, page = self.open_page(
                    browser_name, self.isolated_url, profile=profile
                )
                wait_for_button(page, "Start empty").click()
                wait_for_button(page, "I understand").click()
                page.get_by_text("Recovery code", exact=True).wait_for(timeout=10000)
                semantic_button(page, "Close").click()
                # Let the initial vault snapshot settle. No later vault change is
                # made before corruption, so the keeper will not write it back.
                page.wait_for_timeout(3000)
                self.assertIsNotNone(page.evaluate("dutivaVault('library').load()"))
                page.evaluate(
                    """async () => {
                        const root = await navigator.storage.getDirectory();
                        const handle = await root.getFileHandle('library.vault');
                        const out = await handle.createWritable();
                        await out.write(new Uint8Array([66, 65, 68, 32, 86, 65, 85, 76, 84]));
                        await out.close();
                    }"""
                )
                context.close()

                _, context, page = self.open_page(
                    browser_name, self.isolated_url, profile=profile
                )
                self.addCleanup(context.close)
                warning = page.locator("flt-semantics").get_by_text(VAULT_NOT_OPENED, exact=True)
                warning.wait_for(timeout=45000)
                start = page.get_by_role("button", name=START_FRESH, exact=True)
                start.first.wait_for(state="visible", timeout=10000)
                if browser_name == "chromium":
                    assert_chromium_accessibility_text(
                        self, page, "encrypted copy couldn’t be opened"
                    )

                start.first.click()
                body = page.locator("flt-semantics").get_by_text(START_FRESH_BODY, exact=True)
                body.wait_for(timeout=10000)
                if browser_name == "chromium":
                    assert_chromium_accessibility_text(
                        self, page, "Starting fresh erases only this browser’s encrypted copy"
                    )
                corrupted = page.evaluate(
                    "async () => [...await dutivaVault('library').load()]"
                )
                page.get_by_role("button", name="Cancel", exact=True).click()
                body.wait_for(state="hidden", timeout=10000)
                self.assertEqual(
                    page.evaluate("async () => [...await dutivaVault('library').load()]"),
                    corrupted,
                    "cancelling recovery must preserve the unreadable vault bytes",
                )

                start.first.click()
                body.wait_for(timeout=10000)
                # The dialog and the underlying action share the same words; the
                # dialog's confirmation is the later semantics node.
                page.get_by_role("button", name=START_FRESH, exact=True).last.click()
                page.get_by_text("Nothing here yet", exact=True).wait_for(timeout=45000)
                self.assertEqual(
                    page.locator("flt-semantics").get_by_text(VAULT_NOT_OPENED, exact=True).count(),
                    0,
                )
                replacement = page.evaluate("dutivaVault('library').load()")
                self.assertIsNotNone(replacement)
                self.assertNotEqual(
                    page.evaluate("async () => [...await dutivaVault('library').load()]"),
                    corrupted,
                    "confirmed recovery must replace the unreadable copy, not silently keep it",
                )

    def test_french_first_render_and_key_flow_are_localized(self):
        profile, context, page = self.open_page("chromium", self.isolated_url, locale="fr-CA")
        self.addCleanup(context.close)
        self.addCleanup(profile.cleanup)
        wait_for_button(page, "Commencer vide").click()
        wait_for_button(page, "Je comprends")
        body = page.locator("body").inner_text()
        self.assertIn("Avant d’ajouter quoi que ce soit", body)
        self.assertIn("Rien ici pour l’instant", body)
        self.assertIn("Ajouter des fichiers", body)
        semantic_button(page, "Je comprends").click()
        page.get_by_text("Code de récupération", exact=True).wait_for(timeout=10000)
        self.assertEqual(semantic_button(page, "Copier").count(), 1)
        self.assertEqual(semantic_button(page, "Fermer").count(), 1)


if __name__ == "__main__":
    unittest.main()
