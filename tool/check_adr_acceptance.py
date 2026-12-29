#!/usr/bin/env python3
"""Check mechanical traceability of the acceptance matrix, not compliance."""
import argparse
from collections import Counter
from pathlib import Path
import re

ROW = re.compile(r'^\| (ADR-(\d{4})-L(\d+)) — \[(docs/adr/[^#]+)#L(\d+)\]\(([^)]+)\): (.*?) \|')
OUTCOMES = {
    'PASS in cited local/disposable suites': 'verified_local_synthetic',
    'PARTIAL: relevant local suites pass; clause-specific end-to-end evidence incomplete': 'partially_verified',
    'PARTIAL: relevant local suites pass; retention/legal release evidence incomplete': 'partially_verified',
    'PARTIAL: local/static evidence passes; runtime, release, legal/privacy or hardware proof outstanding': 'partially_verified_operational_gap',
    'NOT VERIFIED: no appropriate executed evidence recorded': 'unverified_gap',
    'N/A: not a current binding requirement': 'not_applicable',
}


def current_source_path(root, source):
    path = root / source
    if path.is_file():
        return path
    if source.startswith('docs/adr/'):
        archived = root / 'docs/archive/adr' / Path(source).name
        if archived.is_file():
            return archived
    return path


def audit(matrix, root=None):
    body = matrix.read_text(encoding='utf-8')
    errors, seen, sources = [], set(), {}
    bindings, outcomes = Counter(), Counter()
    for line in body.splitlines():
        if not re.match(r'^\| ADR-\d{4}-L\d+ —', line):
            continue
        m = ROW.match(line)
        cells = re.split(r'(?<!\\) \| ', line[2:-2])
        if not m or len(cells) != 10:
            errors.append(f'Malformed row: {line[:100]}')
            continue
        key, adr, n, source, link_n, link, excerpt = m.groups()
        if key in seen:
            errors.append(f'Duplicate: {key}')
        seen.add(key)
        if n != link_n or not source.startswith(f'docs/adr/{adr}-') or link != f'../archive/adr/{Path(source).name}':
            errors.append(f'Source link mismatch: {key}')
        binding, outcome = cells[1], OUTCOMES.get(cells[8])
        bindings[binding] += 1
        if outcome is None:
            errors.append(f'Unknown result: {key}')
        else:
            outcomes[outcome] += 1
            if (binding == 'binding') == (outcome == 'not_applicable'):
                errors.append(f'Binding/result mismatch: {key}')
        if root is not None:
            if source not in sources:
                path = current_source_path(root, source)
                sources[source] = path.read_text(encoding='utf-8').splitlines() if path.is_file() else []
            lines = sources[source]
            if not 0 < int(n) <= len(lines) or excerpt.replace(r'\|', '|').strip() not in lines[int(n)-1].strip():
                errors.append(f'Source excerpt mismatch: {key}')
    for counts, heading in [(bindings, 'Binding classification'), (outcomes, 'Verification outcome')]:
        expected = re.search(r'\| '+heading+r' \| Count \|\n\|[^\n]+\|\n((?:\| [^\n]+ \| \d+ \|\n)+)', body)
        declared = Counter({name: int(count) for name, count in re.findall(r'\| ([^|]+?) \| (\d+) \|', expected.group(1))}) if expected else Counter()
        if not declared or counts != declared:
            errors.append(f'{heading} counts differ: actual {dict(counts)}, declared {dict(declared)}')
    if not seen:
        errors.append('No anchor rows found')
    print(f'{len(seen)} unique anchors; {dict(bindings)}; {dict(outcomes)}')
    print('Source checks: ' + ('executed' if root is not None else 'NOT executed (matrix only)'))
    for error in errors:
        print(error)
    return not errors


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument('--matrix', type=Path)
    parser.add_argument('--matrix-only', action='store_true')
    args = parser.parse_args()
    matrix = args.matrix or args.root / 'docs/validation/adr-final-acceptance.md'
    raise SystemExit(0 if audit(matrix, None if args.matrix_only else args.root) else 1)
