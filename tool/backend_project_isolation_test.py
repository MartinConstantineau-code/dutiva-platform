#!/usr/bin/env python3
"""Mutation-sensitive tests for backend project-isolation scanning."""

from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

SOURCE = Path(__file__).with_name("check_backend_project_isolation.py")


class BackendProjectIsolationTest(unittest.TestCase):
    def fixture(self, root: Path) -> Path:
        tool = root / "tool"
        tool.mkdir()
        shutil.copy(SOURCE, tool / SOURCE.name)
        for product in ("hr", "invest", "wellness", "press", "ops", "sentinel", "library"):
            migrations = root / "backends" / product / "supabase" / "migrations"
            migrations.mkdir(parents=True)
            (migrations / "0001_self.sql").write_text("select 1;\n")
        return root

    def check(self, mutate) -> subprocess.CompletedProcess[str]:
        with tempfile.TemporaryDirectory(prefix="backend-project-isolation-") as tmp:
            root = self.fixture(Path(tmp))
            mutate(root)
            return subprocess.run(
                [sys.executable, str(root / "tool" / SOURCE.name)],
                text=True,
                capture_output=True,
                check=False,
            )

    def test_clean_fixture_passes(self) -> None:
        result = self.check(lambda root: None)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("backend project isolation passed", result.stdout)

    def test_own_project_url_is_allowed(self) -> None:
        def mutate(root: Path) -> None:
            migration = root / "backends" / "hr" / "supabase" / "migrations" / "0002_own.sql"
            migration.write_text(
                "select net.http_post('https://khtwpxnvziiyplaflwru.supabase.co/functions/v1/hr');\n"
            )

        result = self.check(mutate)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_foreign_project_url_is_rejected(self) -> None:
        def mutate(root: Path) -> None:
            migration = root / "backends" / "hr" / "supabase" / "migrations" / "0002_foreign.sql"
            migration.write_text(
                "select net.http_post('https://agzqfnalvgzlyhclwllm.supabase.co/functions/v1/invest');\n"
            )

        result = self.check(mutate)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("invest project ref", result.stderr)

    def test_unknown_project_url_is_rejected(self) -> None:
        def mutate(root: Path) -> None:
            function = root / "backends" / "invest" / "supabase" / "functions" / "invest-ai"
            function.mkdir(parents=True)
            (function / "index.ts").write_text(
                "const url = 'https://abcdefghijabcdefghij.supabase.co/rest/v1/x';\n"
            )

        result = self.check(mutate)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("unknown project ref", result.stderr)

    def test_foreign_data_wrapper_is_rejected(self) -> None:
        def mutate(root: Path) -> None:
            migration = root / "backends" / "ops" / "supabase" / "migrations" / "0002_fdw.sql"
            migration.write_text("create extension postgres_fdw;\n")

        result = self.check(mutate)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("postgres_fdw", result.stderr)

    def test_replication_publication_is_rejected(self) -> None:
        def mutate(root: Path) -> None:
            migration = root / "backends" / "press" / "supabase" / "migrations" / "0002_pub.sql"
            migration.write_text("create publication cross_project_copy;\n")

        result = self.check(mutate)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("create publication", result.stderr.lower())

    def test_migration_dblink_is_rejected(self) -> None:
        def mutate(root: Path) -> None:
            migration = root / "backends" / "sentinel" / "supabase" / "migrations" / "0002_dblink.sql"
            migration.write_text("select * from dblink('dbname=foreign', 'select 1') as x(a int);\n")

        result = self.check(mutate)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("dblink", result.stderr)


    def test_every_forbidden_query_and_replication_form_is_reported(self) -> None:
        forms = {
            "fdw.sql": "create extension postgres_fdw;\n",
            "server.sql": "create server foreign_src foreign data wrapper postgres_fdw;\n",
            "foreign_table.sql": "create foreign table copied_rows () server foreign_src;\n",
            "publication.sql": "create publication copied_rows;\n",
            "subscription.sql": "create subscription copied_rows connection 'dbname=x' publication copied_rows;\n",
        }

        def mutate(root: Path) -> None:
            migrations = root / "backends" / "wellness" / "supabase" / "migrations"
            for index, (name, sql) in enumerate(forms.items(), start=2):
                (migrations / f"000{index}_{name}").write_text(sql)

        result = self.check(mutate)
        self.assertNotEqual(result.returncode, 0)
        for expected in (
            "postgres_fdw",
            "create server",
            "create foreign table",
            "create publication",
            "create subscription",
        ):
            self.assertIn(expected, result.stderr.lower())


if __name__ == "__main__":
    unittest.main()
