#!/usr/bin/env python3
"""Mutation-sensitive regression tests for check_legacy_boundary.py."""

from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

SOURCE = Path(__file__).with_name("check_legacy_boundary.py")


class LegacyBoundaryTest(unittest.TestCase):
    def run_checker(self, root: Path) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [sys.executable, str(root / "check_legacy_boundary.py")],
            text=True,
            capture_output=True,
            check=False,
        )

    def fixture(self, root: Path) -> Path:
        product = root / "hr"
        (product / "supabase" / "migrations").mkdir(parents=True)
        (product / "supabase" / "functions").mkdir(parents=True)
        shutil.copy(SOURCE, product / "check_legacy_boundary.py")
        # The script is normally one directory deeper, under scripts/. Put it
        # there so parents[1] selects the fixture product, as in the repo.
        scripts = product / "scripts"
        scripts.mkdir()
        shutil.move(str(product / "check_legacy_boundary.py"), scripts / "check_legacy_boundary.py")
        return product

    def check(self, mutate) -> subprocess.CompletedProcess[str]:
        with tempfile.TemporaryDirectory(prefix="hr-legacy-boundary-test-") as tmp:
            product = self.fixture(Path(tmp))
            mutate(product)
            return self.run_checker(product / "scripts")

    def test_clean_fixture_passes(self) -> None:
        result = self.check(lambda product: None)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("no new tables, jobs, trigger helpers or edge endpoints", result.stdout)

    def test_new_cross_product_table_is_rejected(self) -> None:
        def mutate(product: Path) -> None:
            migration = product / "supabase" / "migrations" / "0999_bad.sql"
            migration.write_text("create table public.invest_new_leak (id uuid);\n")

        result = self.check(mutate)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("invest_new_leak", result.stderr)

    def test_post_retirement_legacy_job_is_rejected(self) -> None:
        def mutate(product: Path) -> None:
            migration = product / "supabase" / "migrations" / "0999_reactivate.sql"
            migration.write_text(
                "select cron.schedule('invest-market-sync-quarter-hour', '* * * * *', 'select 1');\n"
            )

        result = self.check(mutate)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("invest-market-sync-quarter-hour", result.stderr)

    def test_post_retirement_trigger_helper_is_rejected(self) -> None:
        def mutate(product: Path) -> None:
            migration = product / "supabase" / "migrations" / "0999_helper.sql"
            migration.write_text("select public.trigger_pr_mentions_sync();\n")

        result = self.check(mutate)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("trigger_pr_mentions_sync", result.stderr)

    def test_retirement_migration_itself_is_allowed_history(self) -> None:
        def mutate(product: Path) -> None:
            migration = product / "supabase" / "migrations" / "0263_retire.sql"
            migration.write_text(
                "-- historical retirement names invest-bot-daily and trigger_invest_bot\n"
            )

        result = self.check(mutate)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_retired_edge_function_directory_is_rejected(self) -> None:
        def mutate(product: Path) -> None:
            endpoint = product / "supabase" / "functions" / "invest-bot"
            endpoint.mkdir()
            (endpoint / "index.ts").write_text("Deno.serve(() => new Response('gone'));\n")

        result = self.check(mutate)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("functions/invest-bot", result.stderr)


if __name__ == "__main__":
    unittest.main()
