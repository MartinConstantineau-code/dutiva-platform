import shutil
import tempfile
import unittest
from pathlib import Path
from tool.check_doc_translations import PAIRS, ROOT, check, fingerprint


class TranslationTest(unittest.TestCase):
    def test_checked_in_pairs(self):
        self.assertEqual(check(ROOT), [])

    def test_stale_missing_and_wrong_review_rejected(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            for source, (dest, _) in PAIRS.items():
                for name in (source, dest):
                    target = root / name
                    target.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copyfile(ROOT / name, target)
            self.assertEqual(check(root), [])
            p = root / 'docs/wiki/Wellness-App.md'
            s = p.read_text()
            p.write_text(s.replace('## Overview\n', '## Overview\n\nChanged behavior.\n', 1))
            self.assertTrue(any('stale source' in e for e in check(root)))
            p.write_text(s)
            p = root / 'docs/fr/HR-App.md'
            t = p.read_text()
            p.write_text(t.replace('review: draft', 'review: approved'))
            self.assertTrue(any('review-record' in e for e in check(root)))
            p.unlink()
            self.assertTrue(any('missing' in e for e in check(root)))

    def test_technical_change_does_not_stale_overview(self):
        source = (ROOT / 'docs/wiki/Wellness-App.md').read_text()
        self.assertEqual(fingerprint(source, 'overview'), fingerprint(source+'\nTechnical edit.\n', 'overview'))


if __name__ == '__main__':
    unittest.main()
