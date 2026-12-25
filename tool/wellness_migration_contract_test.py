"""Wellness migration-runner transaction-boundary checks."""
import unittest
from pathlib import Path

from migration_contract import PIPELINE_INCOMPATIBLE, TRANSACTION_CONTROL, migration_failures

ROOT = Path(__file__).resolve().parents[1]
MIGRATIONS = ROOT / "backends" / "wellness" / "supabase" / "migrations"


class WellnessMigrationContractTest(unittest.TestCase):
    def test_migrations_leave_transaction_control_to_the_runner(self):
        self.assertEqual([], migration_failures(MIGRATIONS, TRANSACTION_CONTROL, "transaction control"))

    def test_migrations_have_no_pipeline_incompatible_statements(self):
        self.assertEqual(
            [], migration_failures(MIGRATIONS, PIPELINE_INCOMPATIBLE, "pipeline-incompatible statement")
        )


if __name__ == "__main__":
    unittest.main()
