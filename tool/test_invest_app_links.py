#!/usr/bin/env python3
"""Invest native app-link deployment and live-smoke policy regressions."""

import contextlib
import importlib.util
import io
import json
import shlex
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DEPLOY = ROOT / "tool" / "deploy_web.sh"
LIVE_SMOKE = ROOT / "tool" / "live_smoke.py"

FINGERPRINT = ":".join(["AA"] * 32)
TEAM_ID = "ABCDEFGHIJ"


def assetlinks(fingerprint=FINGERPRINT, package="ca.dutiva.invest"):
    return json.dumps([
        {
            "relation": ["delegate_permission/common.handle_all_urls"],
            "target": {
                "namespace": "android_app",
                "package_name": package,
                "sha256_cert_fingerprints": [fingerprint],
            },
        }
    ])


def aasa(team_id=TEAM_ID):
    return json.dumps({
        "applinks": {
            "details": [
                {
                    "appIDs": [f"{team_id}.ca.dutiva.dutivaInvest"],
                    "components": [{"/": "/app/*"}],
                }
            ]
        }
    })


def deploy_function() -> str:
    text = DEPLOY.read_text()
    start = text.index("validate_invest_app_links() {")
    end = text.index("\n}\n", start) + len("\n}\n")
    return text[start:end]


def write_site(base: Path, asset_text: str | None, aasa_text: str | None) -> None:
    well_known = base / ".well-known"
    well_known.mkdir(parents=True)
    if asset_text is not None:
        (well_known / "assetlinks.json").write_text(asset_text)
    if aasa_text is not None:
        (well_known / "apple-app-site-association").write_text(aasa_text)


def run_deploy_validator(base: Path) -> subprocess.CompletedProcess[str]:
    script = (
        "prod=1\n"
        + deploy_function()
        + f"\nvalidate_invest_app_links {shlex.quote(str(base))}\n"
    )
    return subprocess.run(
        ["bash", "-c", script],
        text=True,
        capture_output=True,
        check=False,
    )


def load_live_smoke():
    spec = importlib.util.spec_from_file_location("live_smoke_test_subject", LIVE_SMOKE)
    module = importlib.util.module_from_spec(spec)
    assert spec.loader is not None
    spec.loader.exec_module(module)
    return module


class DeployValidatorTest(unittest.TestCase):
    def validate(self, asset_text: str | None, aasa_text: str | None):
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            write_site(base, asset_text, aasa_text)
            return run_deploy_validator(base)

    def assert_rejected(self, asset_text: str | None, aasa_text: str | None, needle: str):
        result = self.validate(asset_text, aasa_text)
        self.assertNotEqual(result.returncode, 0, result.stderr)
        self.assertIn(needle, result.stderr)

    def test_paired_placeholders_are_the_one_deferred_state(self):
        result = self.validate(
            assetlinks("REPLACE_WITH_RELEASE_SIGNING_FINGERPRINT"),
            aasa("REPLACE_WITH_TEAM_ID"),
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("deferred", result.stderr)

    def test_valid_release_identifiers_pass(self):
        result = self.validate(assetlinks(), aasa())
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn("not production-ready", result.stderr)

    def test_partial_migration_is_fatal(self):
        result = self.validate(assetlinks(), aasa("REPLACE_WITH_TEAM_ID"))
        self.assertNotEqual(result.returncode, 0, result.stderr)
        self.assertIn("partial Invest app-link migration", result.stderr)

    def test_missing_file_wrong_target_and_malformed_identifiers_are_fatal(self):
        self.assert_rejected(None, aasa(), "assetlinks.json missing")
        self.assert_rejected(assetlinks(package="ca.dutiva.other"), aasa(), "no ca.dutiva.invest target")
        self.assert_rejected(assetlinks("not-a-sha256"), aasa(), "no SHA-256 release signing fingerprint")
        self.assert_rejected(assetlinks(), aasa("not-a-team-id"), "no Apple Team ID")


class LiveSmokeTest(unittest.TestCase):
    def smoke(self, bodies: dict[str, tuple[int, str]]):
        module = load_live_smoke()
        old_request = module.request
        calls = []

        def fake_request(url, method="GET", headers=None):
            filename = url.rsplit("/", 1)[-1]
            calls.append(filename)
            status, text = bodies.get(filename, (404, ""))
            return status, {}, text.encode()

        module.request = fake_request
        module.failures.clear()
        module.deferrals.clear()
        module.passes = 0
        try:
            with contextlib.redirect_stdout(io.StringIO()):
                module.check_app_links()
            return module, calls
        finally:
            module.request = old_request

    def test_live_placeholders_defer_without_becoming_passes_or_failures(self):
        module, _ = self.smoke({
            "assetlinks.json": (200, assetlinks("REPLACE_WITH_RELEASE_SIGNING_FINGERPRINT")),
            "apple-app-site-association": (200, aasa("REPLACE_WITH_TEAM_ID")),
        })
        self.assertEqual(module.failures, [])
        self.assertEqual(len(module.deferrals), 1)
        self.assertEqual(module.passes, 0)

    def test_live_valid_identifiers_pass_both_platform_checks(self):
        module, _ = self.smoke({
            "assetlinks.json": (200, assetlinks()),
            "apple-app-site-association": (200, aasa()),
        })
        self.assertEqual(module.failures, [])
        self.assertEqual(module.deferrals, [])
        self.assertEqual(module.passes, 2)

    def test_live_partial_malformed_missing_and_wrong_target_fail(self):
        cases = [
            (
                {
                    "assetlinks.json": (200, assetlinks()),
                    "apple-app-site-association": (200, aasa("REPLACE_WITH_TEAM_ID")),
                },
                "partial migration",
            ),
            (
                {
                    "assetlinks.json": (200, assetlinks("bad")),
                    "apple-app-site-association": (200, aasa()),
                },
                "no SHA-256 signing fingerprint",
            ),
            (
                {
                    "assetlinks.json": (404, ""),
                    "apple-app-site-association": (200, aasa()),
                },
                "status 404",
            ),
            (
                {
                    "assetlinks.json": (200, assetlinks(package="ca.dutiva.other")),
                    "apple-app-site-association": (200, aasa()),
                },
                "no ca.dutiva.invest Android target",
            ),
        ]
        for bodies, needle in cases:
            with self.subTest(needle=needle):
                module, _ = self.smoke(bodies)
                self.assertTrue(any(needle in failure for failure in module.failures), module.failures)


if __name__ == "__main__":
    unittest.main()
