#!/usr/bin/env python3
"""Check paired reader-facing translations without treating hashes as review."""
import argparse
import hashlib
import os
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
PRODUCTS = ('Wellness-App', 'Invest-App', 'HR-App', 'Careers-App', 'Library-App',
            'Press-App', 'Ops-App', 'Sentinel-App', 'Imported-personal-apps')
PAIRS = {'docs/README.md': ('docs/fr/README.md', 'reader-guide'), **{
    f'docs/wiki/{name}.md': (f'docs/fr/{name}.md', 'overview') for name in PRODUCTS}}


def fingerprint(text, scope):
    if scope == 'reader-guide':
        # Include the sole-repository rule and all reader-facing text.
        start = '\n`dutiva-platform` is the only maintained repository'
        end = '\n## Dutiva documentation map\n'
    elif scope == 'overview':
        start, end = '\n## Overview\n', '\n## More technical details\n'
    else:
        raise ValueError(f'unknown scope {scope}')
    if text.count(start) != 1 or text.count(end) != 1:
        raise ValueError(f'{scope}: missing or repeated section boundary')
    a, b = text.index(start), text.index(end)
    if a >= b:
        raise ValueError(f'{scope}: section boundaries out of order')
    return hashlib.sha256(text[a:b].encode('utf-8')).hexdigest()


def check(root):
    errors = []
    expected = {dest for dest, _ in PAIRS.values()}
    actual = {p.relative_to(root).as_posix() for p in (root / 'docs/fr').glob('*.md')}
    if actual != expected:
        errors.append(f'French pages differ: missing {sorted(expected-actual)}, unexpected {sorted(actual-expected)}')
    for source, (dest, scope) in PAIRS.items():
        try:
            original = (root / source).read_text(encoding='utf-8')
            translated = (root / dest).read_text(encoding='utf-8')
            blocks = re.findall(r'<!-- translation-metadata\n(.*?)\n-->', translated, re.S)
            if len(blocks) != 1:
                raise ValueError('expected one metadata block')
            fields = dict(line.split(': ', 1) for line in blocks[0].splitlines())
            if fields.get('source') != source or fields.get('scope') != scope:
                raise ValueError('incorrect source or scope')
            if fields.get('source-sha256') != fingerprint(original, scope):
                raise ValueError('stale source fingerprint; reconcile translation before updating it')
            if fields.get('review') != 'draft':
                raise ValueError('reviewed translations need an explicit review-record workflow; currently only drafts are supported')
            if 'à réviser' not in translated or '## Renseignements techniques' not in translated:
                raise ValueError('missing review warning or technical reference')
            forward = os.path.relpath(root / dest, (root / source).parent).replace(os.sep, '/')
            backward = os.path.relpath(root / source, (root / dest).parent).replace(os.sep, '/')
            if f']({forward})' not in original or f']({backward})' not in translated:
                raise ValueError('missing paired navigation')
        except (OSError, ValueError) as exc:
            errors.append(f'{dest}: {exc}')
    return errors


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--fingerprint', choices=PAIRS, help='print source digest, never edit a translation')
    args = parser.parse_args()
    if args.fingerprint:
        print(fingerprint((ROOT / args.fingerprint).read_text(encoding='utf-8'), PAIRS[args.fingerprint][1]))
        return 0
    errors = check(ROOT)
    if errors:
        print('\n'.join(errors), file=sys.stderr)
        return 1
    print(f'{len(PAIRS)} French reading drafts: source fingerprints and navigation match (not language approval)')
    return 0


if __name__ == '__main__':
    sys.exit(main())
