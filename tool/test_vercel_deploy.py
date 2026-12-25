#!/usr/bin/env python3
import hashlib
import json
import tempfile
import threading
import sys
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import vercel_deploy


class VercelMock:
    def __init__(self, states=None):
        self.states = list(states or ["QUEUED", "READY"])
        self.uploads = []
        self.created = None
        self.server = ThreadingHTTPServer(("127.0.0.1", 0), self.handler())
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()
        self.base = f"http://127.0.0.1:{self.server.server_port}"

    def close(self):
        self.server.shutdown()
        self.server.server_close()
        self.thread.join()

    def handler(self):
        outer = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *_):
                pass

            def read_body(self):
                return self.rfile.read(int(self.headers.get("content-length", "0")))

            def answer(self, status, body=b""):
                self.send_response(status)
                self.send_header("content-length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def do_POST(self):
                body = self.read_body()
                if self.path.startswith("/v2/files"):
                    outer.uploads.append({
                        "path": self.path,
                        "digest": self.headers.get("x-vercel-digest"),
                        "length": self.headers.get("content-length"),
                        "body": body,
                    })
                    self.answer(200)
                    return
                if self.path.startswith("/v13/deployments"):
                    outer.created = {
                        "path": self.path,
                        "json": json.loads(body.decode()),
                        "authorization": self.headers.get("authorization"),
                    }
                    self.answer(200, json.dumps({
                        "id": "dpl_test",
                        "url": "preview.example.test",
                        "readyState": "QUEUED",
                    }).encode())
                    return
                self.answer(404)

            def do_GET(self):
                if self.path.startswith("/v13/deployments/dpl_test"):
                    state = outer.states.pop(0) if outer.states else "READY"
                    self.answer(200, json.dumps({
                        "id": "dpl_test",
                        "url": "preview.example.test",
                        "readyState": state,
                    }).encode())
                    return
                self.answer(404)

        return Handler


def fixture(root: Path):
    (root / ".vercel").mkdir()
    (root / ".vercel" / "project.json").write_text(json.dumps({
        "projectId": "prj_test",
        "orgId": "team_test",
        "projectName": "dutiva-website",
    }))
    (root / "public").mkdir()
    (root / "public" / "index.html").write_text("hello", encoding="utf-8")
    (root / "public" / "binary.wasm").write_bytes(b"\x00asm\x01")
    (root / "vercel.json").write_text('{"outputDirectory":"public"}\n', encoding="utf-8")
    (root / "middleware.js").write_text("export default function middleware() {}\n", encoding="utf-8")


class VercelDeployTest(unittest.TestCase):
    def test_uploads_exact_sha1_references_and_polls_until_ready(self):
        with tempfile.TemporaryDirectory() as td:
            stage = Path(td)
            fixture(stage)
            mock = VercelMock()
            try:
                deployment_id, url = vercel_deploy.deploy(
                    stage,
                    production=True,
                    token="token-test",
                    api_base=mock.base,
                    timeout=10,
                    poll_interval=0,
                )
            finally:
                mock.close()

        self.assertEqual(deployment_id, "dpl_test")
        self.assertEqual(url, "https://preview.example.test")
        self.assertEqual(len(mock.uploads), 4)
        by_digest = {u["digest"]: u for u in mock.uploads}
        index = "hello".encode()
        index_sha = hashlib.sha1(index).hexdigest()
        self.assertEqual(by_digest[index_sha]["body"], index)
        self.assertEqual(by_digest[index_sha]["length"], str(len(index)))
        self.assertIn("teamId=team_test", mock.uploads[0]["path"])

        created = mock.created
        self.assertEqual(created["authorization"], "Bearer token-test")
        self.assertIn("forceNew=1", created["path"])
        self.assertIn("skipAutoDetectionConfirmation=1", created["path"])
        payload = created["json"]
        self.assertEqual(payload["name"], "dutiva-website")
        self.assertEqual(payload["project"], "prj_test")
        self.assertEqual(payload["target"], "production")
        files = {f["file"]: f for f in payload["files"]}
        self.assertEqual(
            sorted(files),
            ["middleware.js", "public/binary.wasm", "public/index.html", "vercel.json"],
        )
        self.assertEqual(files["public/index.html"]["sha"], index_sha)
        self.assertEqual(files["public/index.html"]["size"], len(index))

    def test_preview_omits_the_production_target(self):
        with tempfile.TemporaryDirectory() as td:
            stage = Path(td)
            fixture(stage)
            mock = VercelMock(states=["READY"])
            try:
                vercel_deploy.deploy(stage, False, "token-test", mock.base, 10, poll_interval=0)
            finally:
                mock.close()
        self.assertNotIn("target", mock.created["json"])

    def test_a_terminal_error_fails_the_deploy(self):
        with tempfile.TemporaryDirectory() as td:
            stage = Path(td)
            fixture(stage)
            mock = VercelMock(states=["ERROR"])
            try:
                with self.assertRaisesRegex(vercel_deploy.DeployError, "failed"):
                    vercel_deploy.deploy(stage, False, "token-test", mock.base, 10, poll_interval=0)
            finally:
                mock.close()

    def test_symlinks_are_refused_before_any_upload(self):
        with tempfile.TemporaryDirectory() as td:
            stage = Path(td)
            fixture(stage)
            (stage / "public" / "link").symlink_to(stage / "vercel.json")
            mock = VercelMock()
            try:
                with self.assertRaisesRegex(vercel_deploy.DeployError, "symlink"):
                    vercel_deploy.deploy(stage, False, "token-test", mock.base, 10, poll_interval=0)
            finally:
                mock.close()
        self.assertEqual(mock.uploads, [])
        self.assertIsNone(mock.created)


if __name__ == "__main__":
    unittest.main()
