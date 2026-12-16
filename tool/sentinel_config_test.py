"""Sentinel edge-function deployment-auth boundary checks."""
import unittest
from pathlib import Path

from edge_config import function_sections, missing_false

ROOT = Path(__file__).resolve().parents[1]
CONFIG = ROOT / "backends" / "sentinel" / "supabase" / "config.toml"
FUNCTIONS = ROOT / "backends" / "sentinel" / "supabase" / "functions"


class SentinelConfigTest(unittest.TestCase):
    def test_in_band_functions_skip_gateway_jwt_for_their_own_proof_boundary(self):
        managed = sorted(
            path.name
            for path in FUNCTIONS.iterdir()
            if path.is_dir() and path.name.startswith("sentinel-managed-")
        )
        expected = sorted(["sentinel-bot", "sentinel-probe", *managed])
        self.assertGreater(len(managed), 0)
        problems = missing_false(CONFIG, expected)
        sections = function_sections(CONFIG)
        stale = sorted(
            name for name in sections
            if name not in managed and name.startswith("sentinel-managed-")
        )
        self.assertEqual([], problems)
        self.assertEqual([], stale)


if __name__ == "__main__":
    unittest.main()
