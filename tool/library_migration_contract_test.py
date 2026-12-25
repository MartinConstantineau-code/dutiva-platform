"""Library migration-runner transaction-boundary checks."""
import unittest
from pathlib import Path

from migration_contract import PIPELINE_INCOMPATIBLE, TRANSACTION_CONTROL, migration_failures

ROOT = Path(__file__).resolve().parents[1]


class LibraryMigrationContractTest(unittest.TestCase):
    def test_migration_inventory_exists(self):
        migrations = ROOT / "backends" / "library" / "supabase" / "migrations"
        self.assertTrue(any(migrations.glob("*.sql")))

    def test_migrations_leave_transaction_control_to_the_runner(self):
        migrations = ROOT / "backends" / "library" / "supabase" / "migrations"
        self.assertEqual([], migration_failures(migrations, TRANSACTION_CONTROL, "transaction control"))

    def test_migrations_have_no_pipeline_incompatible_statements(self):
        migrations = ROOT / "backends" / "library" / "supabase" / "migrations"
        self.assertEqual(
            [],
            migration_failures(migrations, PIPELINE_INCOMPATIBLE, "pipeline-incompatible statement"),
        )


if __name__ == "__main__":
    unittest.main()
