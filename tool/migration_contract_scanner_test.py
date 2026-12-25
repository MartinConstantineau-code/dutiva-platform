"""Regression checks for SQL-aware migration contract scanning."""
import tempfile
import unittest
from pathlib import Path

from migration_contract import PIPELINE_INCOMPATIBLE, TRANSACTION_CONTROL, migration_failures


class MigrationContractScannerTest(unittest.TestCase):
    def test_literals_and_comments_do_not_count_as_migration_statements(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "0001_fixture.sql").write_text(
                "insert into corpus(body) values\n"
                "('sound cannot travel in a vacuum; begin;'),\n"
                "(E'escaped \\' vacuum');\n"
                "-- vacuum;\n"
                "/* create database ignored; /* nested */ still ignored */\n"
                "select $$\n"
                "vacuum;\n"
                "begin;\n"
                "$$;\n"
            )
            self.assertEqual([], migration_failures(root, PIPELINE_INCOMPATIBLE, "pipeline"))
            self.assertEqual([], migration_failures(root, TRANSACTION_CONTROL, "transaction"))

    def test_real_statements_keep_their_source_lines(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "0001_fixture.sql").write_text(
                "select 'vacuum';\n"
                "\n"
                "vacuum;\n"
                "begin;\n"
            )
            self.assertEqual(
                ["0001_fixture.sql:3: pipeline"],
                migration_failures(root, PIPELINE_INCOMPATIBLE, "pipeline"),
            )
            self.assertEqual(
                ["0001_fixture.sql:4: transaction"],
                migration_failures(root, TRANSACTION_CONTROL, "transaction"),
            )


if __name__ == "__main__":
    unittest.main()
