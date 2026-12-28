"""Library sync conformance runner static contract checks."""
import importlib.util
import json
import os
from pathlib import Path
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
RUNNER_PATH = ROOT / "tool" / "library_sync_conformance.py"
MANIFEST_PATH = ROOT / "docs/specs" / "library-sync-conformance-cases.json"

spec = importlib.util.spec_from_file_location("library_sync_conformance", RUNNER_PATH)
runner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runner)


class LibrarySyncConformanceContractTest(unittest.TestCase):
    def test_manifest_is_machine_readable_dependency_ordered_and_implemented(self):
        manifest = json.loads(MANIFEST_PATH.read_text())
        cases = manifest["cases"]
        ids = [case["id"] for case in cases]
        self.assertEqual(len(ids), len(set(ids)))
        self.assertEqual(set(ids), set(runner.CASE_IMPL))
        seen = set()
        for case in cases:
            for dependency in case.get("dependsOn", []):
                self.assertIn(dependency, ids)
                self.assertIn(dependency, seen, f"{case['id']} appears before dependency {dependency}")
            seen.add(case["id"])
        self.assertIn("not full DLS1 conformance", manifest["status"])

    def test_credentials_require_indirection(self):
        with self.assertRaises(ValueError):
            runner.load_credential("literal-token", "member token")
        with tempfile.TemporaryDirectory() as directory:
            secret_path = Path(directory) / "token"
            secret_path.write_text("file-token\n")
            self.assertEqual("file-token", runner.load_credential(f"file:{secret_path}", "member token"))
            self.assertEqual("file-token", runner.load_credential(str(secret_path), "member token"))
        os.environ["LIBRARY_CONFORMANCE_TEST_TOKEN"] = "env-token"
        try:
            self.assertEqual(
                "env-token",
                runner.load_credential("env:LIBRARY_CONFORMANCE_TEST_TOKEN", "member token"),
            )
        finally:
            os.environ.pop("LIBRARY_CONFORMANCE_TEST_TOKEN", None)

    def test_external_endpoint_urls_do_not_send_credentials_over_plaintext_network_http(self):
        self.assertEqual("https://sync.example.test", runner.endpoint_url_allowed("https://sync.example.test", "sync"))
        self.assertEqual("http://127.0.0.1:43200", runner.endpoint_url_allowed("http://127.0.0.1:43200", "sync"))
        self.assertEqual("http://localhost:43200/", runner.endpoint_url_allowed("http://localhost:43200/", "sync"))
        for value in (
            "http://192.168.1.10:43200",
            "http://sync.example.test",
            "ftp://sync.example.test",
            "https://user:pass@sync.example.test",
            "https://sync.example.test/?token=secret",
        ):
            with self.subTest(value=value), self.assertRaises(ValueError):
                runner.endpoint_url_allowed(value, "sync")

    def test_portable_live_smoke_uses_endpoint_neutral_runner(self):
        wrapper = (ROOT / "backends/library/portable/tests/live_test.py").read_text()
        self.assertIn("tool/library_sync_conformance.py", wrapper)
        self.assertIn("portable-local", wrapper)
        self.assertNotIn("ThreadingHTTPServer", wrapper)

    def test_report_schema_marks_subset_incomplete(self):
        source = RUNNER_PATH.read_text()
        self.assertIn('"conformanceComplete": False', source)
        self.assertIn('"passed": 0, "failed": 0, "skipped": 0', source)
        self.assertIn("def reference_local_fixture", source)
        self.assertIn("def portable_local_fixture", source)
        self.assertNotIn("reference-local conformance extraction is not implemented yet", source)
        self.assertIn("--destructive-member-fixture", source)
        self.assertIn("other profile mutates and erases", source)
        self.assertIn("class NoRedirectHandler", source)
        self.assertIn("JSON_OPENER.open", source)
        self.assertIn("200 <= put_status < 300", source)
        self.assertIn("PutNoContentObjectStore", source)
        self.assertIn("PGRST_SERVER_HOST=127.0.0.1", source)


if __name__ == "__main__":
    unittest.main()
