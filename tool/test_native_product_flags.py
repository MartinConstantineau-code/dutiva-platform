"""Focused tests for the native product configuration guard."""
import unittest
from pathlib import Path
from check_native_product_flags import check_flags, PRODUCTS

ROOT = Path(__file__).resolve().parents[1]


class TestFlags(unittest.TestCase):
    def source(self, product):
        return (ROOT / 'apps' / product / 'cargokit.properties').read_text(encoding='utf-8')

    def test_all_actual_configs(self):
        for product in PRODUCTS:
            with self.subTest(product=product):
                self.assertEqual([], check_flags(product, self.source(product)))

    def test_reject_mutations(self):
        original = self.source('invest')
        line = 'dutivaBridgeCargoFlags.release=--no-default-features --features invest'
        self.assertIn(line, original)
        replacements = [
            line + ',wellness', line + ',all-products', line + ',preview',
            line + ',local-voice', line + ',invest',
            line.replace('--no-default-features ', ''), line + ' --all-features',
            line.replace('features invest', 'features wellness'), '', line + '\n' + line,
        ]
        for bad in replacements:
            with self.subTest(bad=bad):
                self.assertTrue(check_flags('invest', original.replace(line, bad)))

    def test_wellness_debug_extras_only(self):
        original = self.source('wellness')
        for old, new in [
            ('features wellness,preview,local-voice,voice-tuning', 'features wellness,preview'),
            ('release=--no-default-features --features wellness',
             'release=--no-default-features --features wellness,voice-tuning'),
        ]:
            with self.subTest(old=old):
                self.assertIn(old, original)
                self.assertTrue(check_flags('wellness', original.replace(old, new)))


if __name__ == '__main__':
    unittest.main(verbosity=2)
