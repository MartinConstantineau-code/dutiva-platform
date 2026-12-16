import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MIGRATIONS = ROOT / "backends" / "sentinel" / "supabase" / "migrations"

TRANSACTION_CONTROL = re.compile(
    r"^\s*(?:begin(?:\s+(?:transaction|work))?\s*;|"
    r"commit(?:\s+(?:transaction|work))?\s*;|"
    r"rollback(?:\s+(?:transaction|work))?(?:\s+to(?:\s+savepoint)?\s+\w+)?\s*;|"
    r"savepoint\s+\w+\s*;|release(?:\s+savepoint)?\s+\w+\s*;|"
    r"start\s+transaction\s*;|end\s+transaction\s*;|abort\s*;)",
    re.IGNORECASE,
)
PIPELINE_INCOMPATIBLE = re.compile(
    r"\b(?:create\s+(?:unique\s+)?index\s+concurrently|drop\s+index\s+concurrently|"
    r"reindex\s+(?:database|table|index)\s+concurrently|vacuum\b|alter\s+system\b|"
    r"cluster\b|create\s+database\b|drop\s+database\b)",
    re.IGNORECASE,
)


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
