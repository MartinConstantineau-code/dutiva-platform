#!/usr/bin/env python3
"""Compare the 36-ADR acceptance snapshot to its independent anchor indexes.

This detects omitted/substituted rows even if summary counts are edited to
match. Logical baseline docs/adr paths are preserved in the frozen matrix and
indexes; full source validation resolves those paths to the physical ADR archive
using the reviewed source-line map and recovered historical source where needed.
It cannot establish normative completeness or executed compliance.
"""
import argparse
import json
from pathlib import Path
from check_adr_acceptance import ROW, audit

RANGES = ((1, 12), (13, 24), (25, 36))


def compare_index(matrix: Path, index_dir: Path) -> list[str]:
    errors = []
    expected = {}
    for lo, hi in RANGES:
        path = index_dir / f'adr-decision-anchors-{lo:04d}-{hi:04d}.json'
        try:
            data = json.loads(path.read_text(encoding='utf-8'))
            adrs = data['adrs']
            if data['schema_version'] != 1 or not isinstance(adrs, list):
                raise ValueError('unknown schema or ADR list')
            if data['adr_count'] != len(adrs):
                errors.append(f'{path.name}: declared ADR count mismatch')
            if sorted(a['id'] for a in adrs) != [f'{i:04d}' for i in range(lo, hi + 1)]:
                errors.append(f'{path.name}: ADR range mismatch')
            count = 0
            for adr in adrs:
                source = adr['path']
                if not source.startswith(f"docs/adr/{adr['id']}-") or not source.endswith('.md'):
                    errors.append(f'{path.name}: invalid ADR source {source}')
                for anchor in adr['anchors']:
                    count += 1
                    key, line = anchor['id'], anchor['line']
                    if type(line) is not int or line < 1 or key != f"ADR-{adr['id']}-L{line}":
                        errors.append(f'{path.name}: invalid anchor identity {key}')
                    if key in expected:
                        errors.append(f'Duplicate indexed anchor: {key}')
                    expected[key] = (source, str(line))
            if count != data['anchor_count']:
                errors.append(f'{path.name}: declared anchor count mismatch')
        except (OSError, ValueError, KeyError, TypeError, AttributeError) as exc:
            errors.append(f'{path.name}: invalid index: {exc}')
    actual = {}
    for row in matrix.read_text(encoding='utf-8').splitlines():
        match = ROW.match(row)
        if match:
            key, _, line, source, _, _, _ = match.groups()
            if key in actual:
                errors.append(f'Duplicate matrix anchor: {key}')
            actual[key] = (source, line)
    for key in sorted(expected.keys() - actual.keys()):
        errors.append(f'Missing indexed anchor: {key}')
    for key in sorted(actual.keys() - expected.keys()):
        errors.append(f'Unexpected matrix anchor: {key}')
    for key in sorted(actual.keys() & expected.keys()):
        if actual[key] != expected[key]:
            errors.append(f'Indexed source mismatch: {key}')
    print(f'Indexed anchors: {len(expected)}; matrix anchors: {len(actual)}')
    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument('--matrix', type=Path)
    parser.add_argument('--index-dir', type=Path)
    parser.add_argument('--matrix-only', action='store_true', help='Skip current ADR source reads, not index comparison')
    args = parser.parse_args()
    index_dir = args.index_dir or args.root / 'docs/validation'
    matrix = args.matrix or index_dir / 'adr-final-acceptance.md'
    errors = compare_index(matrix, index_dir)
    valid = audit(matrix, None if args.matrix_only else args.root)
    for error in errors:
        print(error)
    return int(bool(errors) or not valid)


if __name__ == '__main__':
    raise SystemExit(main())
