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
ANDROID_PLACEHOLDER = "REPLACE_WITH_RELEASE_SIGNING_SHA256"
APPLE_PLACEHOLDER = "REPLACE_WITH_TEAM_ID"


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


def assetlinks_with_note(fingerprint=FINGERPRINT, note="REPLACE_WITH"):
    rows = json.loads(assetlinks(fingerprint))
    rows[0]["note"] = note
    return json.dumps(rows)


def aasa_with_note(team_id=TEAM_ID, note="REPLACE_WITH"):
    data = json.loads(aasa(team_id))
    data["note"] = note
    return json.dumps(data)


def assetlinks_mixed():
    rows = json.loads(assetlinks(FINGERPRINT))
    rows[0]["target"]["sha256_cert_fingerprints"].append(ANDROID_PLACEHOLDER)
    return json.dumps(rows)


def aasa_mixed():
    data = json.loads(aasa(TEAM_ID))
    data["applinks"]["details"][0]["appIDs"].append(f"{APPLE_PLACEHOLDER}.ca.dutiva.dutivaInvest")
    return json.dumps(data)


def deploy_function() -> str:
    text = DEPLOY.read_text()
    start = text.index("validate_invest_app_links() {")
    end = text.index("\n}\n", start) + len("\n}\n")
    return text[start:end]


def write_site(base: Path, asset_text: str | None, aasa_text: str | None) -> None:
    well_known = base / ".well-known"
    well_known.mkdir(parents=True)
    if asset_text is not None:
        target = well_known / "assetlinks.json"
        target.write_bytes(asset_text) if isinstance(asset_text, bytes) else target.write_text(asset_text)
    if aasa_text is not None:
        target = well_known / "apple-app-site-association"
        target.write_bytes(aasa_text) if isinstance(aasa_text, bytes) else target.write_text(aasa_text)


def run_deploy_validator(base: Path, production=True) -> subprocess.CompletedProcess[str]:
    script = (
        "set -euo pipefail\n"
        + f"root={shlex.quote(str(ROOT))}\n"
        + ("prod=1\n" if production else "prod=\n")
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
    def validate(self, asset_text, aasa_text, production=True):
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            write_site(base, asset_text, aasa_text)
            return run_deploy_validator(base, production)

    def assert_rejected(self, asset_text: str | None, aasa_text: str | None, needle: str):
        result = self.validate(asset_text, aasa_text)
        self.assertNotEqual(result.returncode, 0, result.stderr)
        self.assertIn(needle, result.stderr)

    def test_paired_placeholders_are_the_one_deferred_state(self):
        result = self.validate(
            assetlinks(ANDROID_PLACEHOLDER),
            aasa(APPLE_PLACEHOLDER),
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("deferred", result.stderr)

    def test_valid_release_identifiers_pass(self):
        result = self.validate(assetlinks(), aasa())
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn("not production-ready", result.stderr)

    def test_partial_migration_is_fatal(self):
        result = self.validate(assetlinks(), aasa(APPLE_PLACEHOLDER))
        self.assertNotEqual(result.returncode, 0, result.stderr)
        self.assertIn("partial Invest app-link migration", result.stderr)

    def test_missing_file_wrong_target_and_malformed_identifiers_are_fatal(self):
        self.assert_rejected(None, aasa(), "assetlinks.json missing")
        self.assert_rejected(assetlinks(package="ca.dutiva.other"), aasa(), "no ca.dutiva.invest target")
        self.assert_rejected(assetlinks("not-a-sha256"), aasa(), "no SHA-256 release signing fingerprint")
        self.assert_rejected(assetlinks(), aasa("not-a-team-id"), "no Apple Team ID")

    def test_unrelated_markers_do_not_defer_invalid_release_identifiers(self):
        result = self.validate(
            assetlinks_with_note("not-a-sha256"),
            aasa_with_note("not-a-team-id"),
        )
        self.assertNotEqual(result.returncode, 0, result.stderr)
        self.assertIn("no SHA-256 release signing fingerprint", result.stderr)
        self.assertIn("no Apple Team ID", result.stderr)
        self.assertNotIn("deferred", result.stderr)

    def test_mixed_real_and_placeholder_identity_is_fatal(self):
        result = self.validate(assetlinks_mixed(), aasa())
        self.assertNotEqual(result.returncode, 0, result.stderr)
        self.assertIn("placeholder remains beside a release identifier", result.stderr)

        result = self.validate(assetlinks(), aasa_mixed())
        self.assertNotEqual(result.returncode, 0, result.stderr)
        self.assertIn("placeholder remains beside a release identifier", result.stderr)

    def test_malformed_placeholder_json_is_fatal_before_deployment(self):
        malformed = assetlinks(ANDROID_PLACEHOLDER)[:-1] + ",]"
        result = self.validate(malformed, aasa(APPLE_PLACEHOLDER))
        self.assertNotEqual(result.returncode, 0, result.stderr)
        self.assertIn("assetlinks.json is not valid JSON", result.stderr)
        self.assertNotIn("deferred", result.stderr)

    def test_utf16_placeholder_file_warns_in_preview_instead_of_aborting(self):
        utf16 = assetlinks(ANDROID_PLACEHOLDER).encode("utf-16")
        result = self.validate(utf16, aasa(APPLE_PLACEHOLDER), production=False)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("assetlinks.json is not valid JSON", result.stderr)
        self.assertIn("warning", result.stderr)
        self.assertNotIn("Traceback", result.stderr)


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
            "assetlinks.json": (200, assetlinks(ANDROID_PLACEHOLDER)),
            "apple-app-site-association": (200, aasa(APPLE_PLACEHOLDER)),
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
                    "apple-app-site-association": (200, aasa(APPLE_PLACEHOLDER)),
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
            (
                {
                    "assetlinks.json": (200, assetlinks_mixed()),
                    "apple-app-site-association": (200, aasa()),
                },
                "placeholder remains beside a release identifier",
            ),
            (
                {
                    "assetlinks.json": (200, assetlinks_with_note("bad")),
                    "apple-app-site-association": (200, aasa_with_note()),
                },
                "no SHA-256 signing fingerprint",
            ),
            (
                {
                    "assetlinks.json": (200, assetlinks(ANDROID_PLACEHOLDER)[:-1] + ",]"),
                    "apple-app-site-association": (200, aasa(APPLE_PLACEHOLDER)),
                },
                "invalid JSON",
            ),
        ]
        for bodies, needle in cases:
            with self.subTest(needle=needle):
                module, _ = self.smoke(bodies)
                self.assertTrue(any(needle in failure for failure in module.failures), module.failures)


if __name__ == "__main__":
    unittest.main()
