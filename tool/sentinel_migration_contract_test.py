import unittest
from pathlib import Path

from migration_contract import PIPELINE_INCOMPATIBLE, TRANSACTION_CONTROL

ROOT = Path(__file__).resolve().parents[1]
MIGRATIONS = ROOT / "backends" / "sentinel" / "supabase" / "migrations"


class SentinelMigrationContractTest(unittest.TestCase):
    def test_transaction_control_pattern_catches_runner_breaking_forms(self):
        for statement in (
            "begin;",
            "  BEGIN TRANSACTION;",
            "commit work;",
            "rollback to savepoint migration_retry;",
            "savepoint migration_retry;",
            "release savepoint migration_retry;",
            "start transaction;",
        ):
            self.assertRegex(statement, TRANSACTION_CONTROL)
        for safe in ("begin", "end transaction", "-- commit;"):
            self.assertNotRegex(safe, TRANSACTION_CONTROL)

    def test_pipeline_incompatible_pattern_catches_concurrent_index_forms(self):
        self.assertRegex(
            "create unique index concurrently example on example(id)",
            PIPELINE_INCOMPATIBLE,
        )
        self.assertRegex("drop index concurrently example", PIPELINE_INCOMPATIBLE)
        self.assertNotRegex("create unique index example on example(id)", PIPELINE_INCOMPATIBLE)

    def test_migrations_leave_transaction_control_to_the_runner(self):
        failures = []
        for path in sorted(MIGRATIONS.glob("*.sql")):
            for number, line in enumerate(path.read_text().splitlines(), 1):
                if TRANSACTION_CONTROL.search(line):
                    failures.append(f"{path.name}:{number}: transaction control")
        self.assertEqual([], failures)

    def test_sql_validation_harnesses_apply_every_migration(self):
        tests = ROOT / "backends" / "sentinel" / "supabase" / "tests"
        harnesses = (
            tests / "sentinel_test.sql",
            tests / "sentinel_live_fixture.sql",
        )
        missing = []
        for harness in harnesses:
            text = harness.read_text()
            for migration in sorted(MIGRATIONS.glob("*.sql")):
                if f"\ir ../migrations/{migration.name}" not in text:
                    missing.append(f"{harness.name}: {migration.name}")
        self.assertEqual([], missing)

    def test_migrations_have_no_pipeline_incompatible_statements(self):
        failures = []
        for path in sorted(MIGRATIONS.glob("*.sql")):
            for number, line in enumerate(path.read_text().splitlines(), 1):
                statement = line.split("--", 1)[0]
                if PIPELINE_INCOMPATIBLE.search(statement):
                    failures.append(f"{path.name}:{number}: pipeline-incompatible statement")
        self.assertEqual([], failures)


if __name__ == "__main__":
    unittest.main()
