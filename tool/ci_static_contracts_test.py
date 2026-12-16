#!/usr/bin/env python3
"""Regression checks that backend static contracts are executable merge gates."""

from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]

CONTRACTS = (
    'tool/backend_edge_config_test.py',
    'tool/sentinel_config_test.py',
    'tool/press_ops_migration_contract_test.py',
    'tool/hr_migration_contract_test.py',
    'tool/invest_migration_contract_test.py',
    'tool/wellness_migration_contract_test.py',
    'tool/migration_contract_scanner_test.py',
    'tool/sentinel_migration_contract_test.py',
)


class CiStaticContractsTest(unittest.TestCase):
    def test_shared_runner_job_executes_every_backend_static_contract(self):
        ci = (ROOT / '.gitlab-ci.yml').read_text()
        self.assertEqual(ci.count('backend-static-contracts:'), 1)
        match = re.search(
            r'^backend-static-contracts:\n((?:  .*\n|\n)+)',
            ci,
            flags=re.MULTILINE,
        )
        self.assertIsNotNone(match)
        job = match.group(1)
        self.assertIn('rules: *branch-or-merge-request', job)
        self.assertIn('stage: test', job)
        self.assertIn('image: python:3.13.5', job)
        for contract in CONTRACTS:
            self.assertIn(f'- python3 {contract}', job)
        self.assertIn('- python3 tool/ci_static_contracts_test.py', job)

    def test_local_gates_execute_every_backend_static_contract(self):
        gates = (ROOT / 'tool' / 'gates.sh').read_text()
        for contract in CONTRACTS:
            self.assertIn(f'run python3 {contract}', gates)


if __name__ == '__main__':
    unittest.main()
