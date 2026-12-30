#!/usr/bin/env python3
"""Guard native build feature selection for ADR-0031.

The accepted debug-only extras are deliberately explicit. Update this list
with the relevant architecture and build checks if a new extra is authorized.
This is a configuration check, not compiled-artifact verification.
"""
from pathlib import Path
import argparse
import shlex

PRODUCTS = ('invest', 'wellness', 'hr', 'careers', 'press', 'ops', 'sentinel', 'library', 'economie')
PROFILES = ('debug', 'profile', 'release')
DEBUG_EXTRAS = {'invest': {'preview'}, 'wellness': {'preview', 'local-voice', 'voice-tuning'}}
PREFIX = 'dutivaBridgeCargoFlags.'


def check_flags(product: str, content: str) -> list[str]:
    errors = []
    seen = set()
    for raw in content.splitlines():
        line = raw.strip()
        if not line or line.startswith('#'):
            continue
        key, sep, value = line.partition('=')
        if not key.startswith(PREFIX):
            continue
        profile = key.removeprefix(PREFIX)
        if not sep or profile not in PROFILES or profile in seen:
            errors.append(f'{product}: invalid or duplicate flags key {key}')
            continue
        seen.add(profile)
        try:
            args = shlex.split(value)
        except ValueError:
            errors.append(f'{product}/{profile}: malformed flags')
            continue
        if len(args) != 3 or args[:2] != ['--no-default-features', '--features']:
            errors.append(f'{product}/{profile}: unexpected cargo flags')
            continue
        features = args[2].split(',')
        expected = {product} | (DEBUG_EXTRAS.get(product, set()) if profile == 'debug' else set())
        if set(features) != expected or len(features) != len(expected):
            errors.append(f'{product}/{profile}: expected {sorted(expected)}, got {features}')
    for missing in sorted(set(PROFILES) - seen):
        errors.append(f'{product}: missing {missing} flags')
    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=Path(__file__).resolve().parents[1])
    args = parser.parse_args()
    errors = []
    for product in PRODUCTS:
        path = args.root / 'apps' / product / 'cargokit.properties'
        if not path.is_file():
            errors.append(f'{product}: missing {path}')
        else:
            errors.extend(check_flags(product, path.read_text(encoding='utf-8')))
    for error in errors:
        print(error)
    if not errors:
        print('All nine native product configurations match the expected feature sets.')
    return int(bool(errors))


if __name__ == '__main__':
    raise SystemExit(main())
