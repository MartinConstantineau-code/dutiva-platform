"""Regression cases for index identity coverage; no product compliance claim."""
import contextlib
import io
import hashlib
import json
from pathlib import Path
import tempfile
import unittest
from check_acceptance_index import RANGES, compare_index
from check_adr_acceptance import audit, current_source_path, SOURCE_MAP


class TestCoverage(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.matrix = self.root / 'matrix.md'
        self.rows = []
        for lo, hi in RANGES:
            adrs = []
            for i in range(lo, hi + 1):
                adr = f'{i:04d}'
                source = f'docs/adr/{adr}-test.md'
                key = f'ADR-{adr}-L5'
                adrs.append({'id': adr, 'path': source, 'anchors': [{'id': key, 'line': 5}]})
                self.rows.append(f'| {key} — [{source}#L5](../adr/{adr}-test.md): test | binding |')
            self.save(lo, hi, {'schema_version': 1, 'adr_count': len(adrs), 'anchor_count': len(adrs), 'adrs': adrs})
        self.write_matrix()

    def path(self, lo, hi):
        return self.root / f'adr-decision-anchors-{lo:04d}-{hi:04d}.json'

    def save(self, lo, hi, data):
        self.path(lo, hi).write_text(json.dumps(data), encoding='utf-8')

    def load(self):
        return json.loads(self.path(1, 12).read_text(encoding='utf-8'))

    def write_matrix(self):
        self.matrix.write_text('\n'.join(self.rows) + '\n', encoding='utf-8')

    def errors(self):
        with contextlib.redirect_stdout(io.StringIO()):
            return compare_index(self.matrix, self.root)

    def assert_error(self, fragment):
        self.assertTrue(any(fragment in e for e in self.errors()), fragment)

    def test_complete(self):
        self.assertEqual([], self.errors())

    def test_omitted_row(self):
        self.rows.pop(0)
        self.write_matrix()
        self.assert_error('Missing indexed anchor: ADR-0001-L5')

    def test_replacement_same_count(self):
        self.rows[0] = self.rows[0].replace('L5', 'L6')
        self.write_matrix()
        self.assert_error('Missing indexed anchor: ADR-0001-L5')
        self.assert_error('Unexpected matrix anchor: ADR-0001-L6')

    def test_same_id_wrong_path(self):
        self.rows[0] = self.rows[0].replace('0001-test.md', '0001-other.md')
        self.write_matrix()
        self.assert_error('Indexed source mismatch: ADR-0001-L5')

    def test_duplicate_matrix(self):
        self.rows.append(self.rows[0])
        self.write_matrix()
        self.assert_error('Duplicate matrix anchor')

    def test_duplicate_index(self):
        data = self.load()
        data['adrs'][0]['anchors'].append(data['adrs'][0]['anchors'][0])
        data['anchor_count'] += 1
        self.save(1, 12, data)
        self.assert_error('Duplicate indexed anchor')

    def test_wrong_index_count(self):
        data = self.load()
        data['anchor_count'] += 1
        self.save(1, 12, data)
        self.assert_error('declared anchor count mismatch')

    def test_missing_index(self):
        self.path(1, 12).unlink()
        self.assert_error('invalid index')

    def test_missing_adr_despite_correct_count(self):
        data = self.load()
        data['adrs'].pop(0)
        data['adr_count'] -= 1
        data['anchor_count'] -= 1
        self.save(1, 12, data)
        self.rows.pop(0)
        self.write_matrix()
        self.assert_error('ADR range mismatch')

    def test_invalid_anchor_identity(self):
        data = self.load()
        data['adrs'][0]['anchors'][0]['line'] = 6
        self.save(1, 12, data)
        self.assert_error('invalid anchor identity')

    def test_bad_schema(self):
        data = self.load()
        data['schema_version'] = 2
        self.save(1, 12, data)
        self.assert_error('invalid index')


class TestArchivedSourceResolution(unittest.TestCase):
    def matrix_row(self, link):
        row = (
            '| ADR-0001-L5 — [docs/adr/0001-test.md#L5]('
            + link
            + '): test | binding | all products | core | evidence | tests | env | commits | PASS in cited local/disposable suites | none |\n'
        )
        return (
            row
            + '\n| Binding classification | Count |\n|---|---|\n| binding | 1 |\n'
            + '\n| Verification outcome | Count |\n|---|---|\n| verified_local_synthetic | 1 |\n'
        )

    def test_logical_baseline_source_resolves_to_archive(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            archived = root / 'docs/archive/adr'
            archived.mkdir(parents=True)
            (archived / '0001-test.md').write_text('one\ntwo\nthree\nfour\ntest\n')
            self.assertEqual(current_source_path(root, 'docs/adr/0001-test.md'), archived / '0001-test.md')
            matrix = root / 'matrix.md'
            matrix.write_text(self.matrix_row('../archive/adr/0001-test.md'))
            self.assertTrue(audit(matrix, root))

    def test_unarchived_hyperlink_target_is_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            archived = root / 'docs/archive/adr'
            archived.mkdir(parents=True)
            (archived / '0001-test.md').write_text('one\ntwo\nthree\nfour\ntest\n')
            matrix = root / 'matrix.md'
            matrix.write_text(self.matrix_row('../adr/0001-test.md'))
            self.assertFalse(audit(matrix, root))

    def test_mapped_sources_and_changed_historical_clause(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            archived = root / 'docs/archive/adr'
            archived.mkdir(parents=True)
            src = archived / '0001-test.md'
            matrix = root / 'matrix.md'
            matrix.write_text(self.matrix_row('../archive/adr/0001-test.md'))
            source_map = root / SOURCE_MAP
            source_map.parent.mkdir(parents=True)
            def write_map(entries):
                source_map.write_text(json.dumps({'schema_version': 1,
                    'baseline_commit': 'a' * 40, 'anchors': entries}))
            key = 'ADR-0001-L5'
            src.write_text('one\ntwo\nthree\nfour\ninserted\ntest\n')
            self.assertFalse(audit(matrix, root))
            write_map({key: {'archive_line': 6}})
            self.assertTrue(audit(matrix, root))
            src.write_text('one\ntwo\nthree\nfour\ninserted\nchanged\ntest\n')
            self.assertFalse(audit(matrix, root))  # do not search other lines
            src.write_text('one\ntwo\nthree\nfour\ninserted\nchanged\n')
            snapshot = archived / '0001-acceptance-baseline.txt'
            historical = b'one\ntwo\nthree\nfour\ntest\n'
            snapshot.write_bytes(historical)
            entry = {'archive_line': 6, 'archive_text': 'changed',
                'historical_snapshot': str(snapshot.relative_to(root)),
                'historical_sha256': hashlib.sha256(historical).hexdigest()}
            write_map({key: entry})
            self.assertTrue(audit(matrix, root))
            snapshot.write_bytes(historical + b'tampered\n')
            self.assertFalse(audit(matrix, root))
            snapshot.write_bytes(historical)
            src.write_text('one\ntwo\nthree\nfour\ninserted\nchanged again\n')
            self.assertFalse(audit(matrix, root))
            src.write_text('one\ntwo\nthree\nfour\ninserted\nchanged\n')
            write_map({key: entry, 'ADR-0001-L8': {'archive_line': 8}})
            self.assertFalse(audit(matrix, root))  # unused mapping
            write_map({key: {'archive_line': 0}})
            self.assertFalse(audit(matrix, root))


if __name__ == '__main__':
    unittest.main(verbosity=2)
