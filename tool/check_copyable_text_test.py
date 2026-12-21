#!/usr/bin/env python3
"""Mutation-sensitive tests for the copyable-text static guard."""
import unittest
from pathlib import Path

from check_copyable_text import check_tree, source_errors

ROOT = Path(__file__).resolve().parents[1]


class CopyableTextGuardTest(unittest.TestCase):
    def test_live_source_tree_passes(self):
        self.assertEqual([], check_tree(ROOT))

    def test_selectable_text_constructor_is_rejected(self):
        errors = source_errors('apps/invest/lib/example.dart', 7, 'SelectableText(words)')
        self.assertEqual(1, len(errors))
        self.assertIn('apps/invest/lib/example.dart:7', errors[0])
        self.assertIn('CopyableText', errors[0])

    def test_explanatory_mentions_without_construction_are_allowed(self):
        self.assertEqual([], source_errors('x.dart', 1, '// SelectableText reaches web as empty text'))
        self.assertEqual([], source_errors('x.dart', 2, 'final text = CopyableText(words);'))


if __name__ == '__main__':
    unittest.main(verbosity=2)
