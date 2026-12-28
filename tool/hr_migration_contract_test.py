"""HR migration-runner transaction-boundary checks."""
import unittest
from pathlib import Path

from migration_contract import PIPELINE_INCOMPATIBLE, TRANSACTION_CONTROL, migration_failures

ROOT = Path(__file__).resolve().parents[1]
MIGRATIONS = ROOT / "backends" / "hr" / "supabase" / "migrations"


class HrLegacyLedgerTest(unittest.TestCase):
    def test_ledger_is_not_stale(self):
        import subprocess
        import sys

        result = subprocess.run(
            [sys.executable, str(ROOT / "tool" / "hr_legacy_ledger.py"), "--check"],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
        )
        self.assertEqual(0, result.returncode, result.stdout)


class HrMigrationContractTest(unittest.TestCase):
    def test_migrations_leave_transaction_control_to_the_runner(self):
        self.assertEqual([], migration_failures(MIGRATIONS, TRANSACTION_CONTROL, "transaction control"))

    def test_migrations_have_no_pipeline_incompatible_statements(self):
        self.assertEqual(
            [], migration_failures(MIGRATIONS, PIPELINE_INCOMPATIBLE, "pipeline-incompatible statement")
        )


if __name__ == "__main__":
    unittest.main()
