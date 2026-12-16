"""Sentinel edge-function deployment-auth boundary checks."""
import unittest
from pathlib import Path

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
        sections = {}
        current = None
        for raw in CONFIG.read_text().splitlines():
            line = raw.strip()
            if line.startswith("[functions.") and line.endswith("]"):
                current = line[len("[functions."):-1]
                sections[current] = {}
            elif current and line.startswith("verify_jwt"):
                sections[current]["verify_jwt"] = line.split("=", 1)[1].split("#", 1)[0].strip()
            elif line.startswith("["):
                current = None
        problems = []
        for name in expected:
            if sections.get(name, {}).get("verify_jwt") != "false":
                problems.append(f"{name}: verify_jwt is not false")
        stale = sorted(
            name for name in sections
            if name not in managed and name.startswith("sentinel-managed-")
        )
        self.assertEqual([], problems)
        self.assertEqual([], stale)


if __name__ == "__main__":
    unittest.main()
