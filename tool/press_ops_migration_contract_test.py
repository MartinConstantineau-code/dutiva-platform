"""Press and Ops migration-runner transaction-boundary checks."""
import unittest
from pathlib import Path

from migration_contract import PIPELINE_INCOMPATIBLE, TRANSACTION_CONTROL, migration_failures

ROOT = Path(__file__).resolve().parents[1]


class PressOpsMigrationContractTest(unittest.TestCase):
    def test_migrations_leave_transaction_control_to_the_runner(self):
        failures = []
        for product in ("press", "ops"):
            migrations = ROOT / "backends" / product / "supabase" / "migrations"
            failures.extend(migration_failures(migrations, TRANSACTION_CONTROL, "transaction control"))
        self.assertEqual([], failures)

    def test_migrations_have_no_pipeline_incompatible_statements(self):
        failures = []
        for product in ("press", "ops"):
            migrations = ROOT / "backends" / product / "supabase" / "migrations"
            failures.extend(
                migration_failures(migrations, PIPELINE_INCOMPATIBLE, "pipeline-incompatible statement")
            )
        self.assertEqual([], failures)


if __name__ == "__main__":
    unittest.main()
