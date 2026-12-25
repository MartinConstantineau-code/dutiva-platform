#!/usr/bin/env python3
"""Guard the shared browser-accessible shape for copyable read-only text.

Flutter web exposes read-only `SelectableText` as an empty editable-text
semantics node. Product UI must use `CopyableText`, which keeps static text in
the browser semantics while preserving selection through a selection surface.
This is a static regression guard, not browser runtime evidence.
"""
from pathlib import Path
import argparse


def source_errors(path: str, line_number: int, line: str) -> list[str]:
    if 'SelectableText(' not in line:
        return []
    return [
        f'{path}:{line_number}: use CopyableText for copyable read-only text; '
        'SelectableText is empty editable-text semantics on Flutter web'
    ]


def check_tree(root: Path) -> list[str]:
    errors = []
    for base in (root / 'apps', root / 'packages'):
        if not base.is_dir():
            continue
        for path in sorted(base.rglob('*.dart')):
            parts = path.relative_to(root).parts
            if 'lib' not in parts:
                continue
            rel = str(path.relative_to(root))
            for number, line in enumerate(path.read_text(encoding='utf-8').splitlines(), 1):
                errors.extend(source_errors(rel, number, line))
    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=Path(__file__).resolve().parents[1])
    args = parser.parse_args()
    errors = check_tree(args.root)
    for error in errors:
        print(error)
    if not errors:
        print('check_copyable_text: clean')
    return int(bool(errors))


if __name__ == '__main__':
    raise SystemExit(main())
