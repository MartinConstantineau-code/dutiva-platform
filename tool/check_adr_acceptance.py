#!/usr/bin/env python3
"""Check mechanical traceability of the acceptance matrix, not compliance."""
import argparse
import hashlib
import json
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


SOURCE_MAP = 'docs/validation/adr-acceptance-source-map.json'


def load_source_map(root):
    path = root / SOURCE_MAP
    if not path.exists():
        return {}
    data = json.loads(path.read_text(encoding='utf-8'))
    if (data.get('schema_version') != 1
            or not re.fullmatch(r'[0-9a-f]{40}', data.get('baseline_commit', ''))
            or not isinstance(data.get('anchors'), dict)):
        raise ValueError('invalid source-map schema or baseline commit')
    for key, entry in data['anchors'].items():
        if (not re.fullmatch(r'ADR-\d{4}-L[1-9]\d*', key)
                or not isinstance(entry, dict)
                or type(entry.get('archive_line')) is not int
                or entry['archive_line'] < 1):
            raise ValueError(f'invalid source-map entry: {key}')
        if set(entry) == {'archive_line'}:
            continue
        if (set(entry) != {'archive_line', 'archive_text', 'historical_snapshot', 'historical_sha256'}
                or entry['historical_snapshot'] != f'docs/archive/adr/{key[4:8]}-acceptance-baseline.txt'
                or not isinstance(entry['archive_text'], str) or not entry['archive_text']
                or not re.fullmatch(r'[0-9a-f]{64}', entry['historical_sha256'])):
            raise ValueError(f'invalid historical source-map entry: {key}')
    return data['anchors']


def verify_excerpt(root, key, n, excerpt, lines, mapping):
    """Verify at an exact recorded line, never search for a convenient match."""
    entry = mapping.get(key)
    actual = entry['archive_line'] if entry else n
    if not 0 < actual <= len(lines):
        return False
    if entry and 'historical_snapshot' in entry:
        # A changed archived clause is not equivalent to the frozen clause.
        # Retain and hash-check the recovered historical source, and check
        # that the explicitly identified newer archived line has not changed.
        raw = (root / entry['historical_snapshot']).read_bytes()
        if hashlib.sha256(raw).hexdigest() != entry['historical_sha256']:
            return False
        historic = raw.decode('utf-8').splitlines()
        return (0 < n <= len(historic) and excerpt in historic[n-1].strip()
                and lines[actual-1] == entry['archive_text']
                and excerpt not in lines[actual-1].strip())
    return excerpt in lines[actual-1].strip()


def audit(matrix, root=None):
    body = matrix.read_text(encoding='utf-8')
    errors, seen, sources = [], set(), {}
    bindings, outcomes = Counter(), Counter()
    mapping, used_mappings = {}, set()
    if root is not None:
        try:
            mapping = load_source_map(root)
        except (OSError, ValueError, TypeError, AttributeError) as exc:
            errors.append(f'Invalid acceptance source map: {exc}')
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
            if key in mapping:
                used_mappings.add(key)
            try:
                valid = verify_excerpt(root, key, int(n), excerpt.replace(r'\|', '|').strip(), lines, mapping)
            except (OSError, ValueError) as exc:
                errors.append(f'Historical source read failed: {key}: {exc}')
                valid = False
            if not valid:
                errors.append(f'Source excerpt mismatch: {key}')
    for key in sorted(mapping.keys() - used_mappings):
        errors.append(f'Unused source-map entry: {key}')
    for counts, heading in [(bindings, 'Binding classification'), (outcomes, 'Verification outcome')]:
        expected = re.search(r'\| '+heading+r' \| Count \|\n\|[^\n]+\|\n((?:\| [^\n]+ \| \d+ \|\n)+)', body)
        declared = Counter({name: int(count) for name, count in re.findall(r'\| ([^|]+?) \| (\d+) \|', expected.group(1))}) if expected else Counter()
        if not declared or counts != declared:
            errors.append(f'{heading} counts differ: actual {dict(counts)}, declared {dict(declared)}')
    if not seen:
        errors.append('No anchor rows found')
    print(f'{len(seen)} unique anchors; {dict(bindings)}; {dict(outcomes)}')
    print('Source checks: ' + ('executed' if root is not None else 'NOT executed (matrix only)'))
    if root is not None and mapping:
        changed = sum('historical_snapshot' in v for v in mapping.values())
        print(f'Source map: {len(mapping)-changed} relocated anchors; {changed} changed archived clauses checked against historical source')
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
