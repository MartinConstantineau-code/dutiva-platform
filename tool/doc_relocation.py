#!/usr/bin/env python3
"""Relocation-aware documentation reference maintenance for the ADR archive migration.

This is deliberately narrow migration tooling. It consumes the explicit relocation
map below, rewrites Markdown link targets relative to the post-move location of both
source and target, and repairs root-style documentation path references without
rewriting external URLs or visible acceptance-matrix source text.
"""
import argparse
import json
import os
from pathlib import Path, PurePosixPath
import re
import sys

RELOCATIONS = {
    "docs/adr/0001-native-platform.md": "docs/archive/adr/0001-native-platform.md",
    "docs/adr/0002-identity-and-cross-domain-memory.md": "docs/archive/adr/0002-identity-and-cross-domain-memory.md",
    "docs/adr/0003-voice-processing.md": "docs/archive/adr/0003-voice-processing.md",
    "docs/adr/0004-voice-sources.md": "docs/archive/adr/0004-voice-sources.md",
    "docs/adr/0005-local-first.md": "docs/archive/adr/0005-local-first.md",
    "docs/adr/0006-who-pays.md": "docs/archive/adr/0006-who-pays.md",
    "docs/adr/0007-wellness-social-first.md": "docs/archive/adr/0007-wellness-social-first.md",
    "docs/adr/0008-web-apps.md": "docs/archive/adr/0008-web-apps.md",
    "docs/adr/0009-wellness-feels-social.md": "docs/archive/adr/0009-wellness-feels-social.md",
    "docs/adr/0010-wellness-home-grove.md": "docs/archive/adr/0010-wellness-home-grove.md",
    "docs/adr/0011-wellness-open-signup-ai-invite.md": "docs/archive/adr/0011-wellness-open-signup-ai-invite.md",
    "docs/adr/0012-wellness-own-model-own-storage.md": "docs/archive/adr/0012-wellness-own-model-own-storage.md",
    "docs/adr/0013-invest-steadying.md": "docs/archive/adr/0013-invest-steadying.md",
    "docs/adr/0014-wellness-own-voice.md": "docs/archive/adr/0014-wellness-own-voice.md",
    "docs/adr/0015-invest-tally-own-and-device-models.md": "docs/archive/adr/0015-invest-tally-own-and-device-models.md",
    "docs/adr/0016-wellness-mind-on-the-phone.md": "docs/archive/adr/0016-wellness-mind-on-the-phone.md",
    "docs/adr/0017-one-shared-look.md": "docs/archive/adr/0017-one-shared-look.md",
    "docs/adr/0018-one-ai-pattern.md": "docs/archive/adr/0018-one-ai-pattern.md",
    "docs/adr/0019-hr-press-ops-sentinel-native.md": "docs/archive/adr/0019-hr-press-ops-sentinel-native.md",
    "docs/adr/0020-hr-native-workspace.md": "docs/archive/adr/0020-hr-native-workspace.md",
    "docs/adr/0021-hr-advisor-ai.md": "docs/archive/adr/0021-hr-advisor-ai.md",
    "docs/adr/0022-press-native.md": "docs/archive/adr/0022-press-native.md",
    "docs/adr/0023-ops-native.md": "docs/archive/adr/0023-ops-native.md",
    "docs/adr/0024-sentinel-native.md": "docs/archive/adr/0024-sentinel-native.md",
    "docs/adr/0025-one-marketing-site.md": "docs/archive/adr/0025-one-marketing-site.md",
    "docs/adr/0026-careers-native-app.md": "docs/archive/adr/0026-careers-native-app.md",
    "docs/adr/0027-one-project-app-subdomains.md": "docs/archive/adr/0027-one-project-app-subdomains.md",
    "docs/adr/0028-library-native-app.md": "docs/archive/adr/0028-library-native-app.md",
    "docs/adr/0029-shelf-compression-dedup.md": "docs/archive/adr/0029-shelf-compression-dedup.md",
    "docs/adr/0030-shared-model-store.md": "docs/archive/adr/0030-shared-model-store.md",
    "docs/adr/0031-per-product-cores.md": "docs/archive/adr/0031-per-product-cores.md",
    "docs/adr/0032-web-vault-key-on-the-passkey.md": "docs/archive/adr/0032-web-vault-key-on-the-passkey.md",
    "docs/adr/0033-pricing.md": "docs/archive/adr/0033-pricing.md",
    "docs/adr/0034-assistant-autonomy.md": "docs/archive/adr/0034-assistant-autonomy.md",
    "docs/adr/0035-sign-in-and-consolidation.md": "docs/archive/adr/0035-sign-in-and-consolidation.md",
    "docs/adr/0036-invest-calls.md": "docs/archive/adr/0036-invest-calls.md",
    "docs/adr/0037-sentinel-managed-protection.md": "docs/archive/adr/0037-sentinel-managed-protection.md",
    "docs/adr/0038-cognitive-accessibility.md": "docs/archive/adr/0038-cognitive-accessibility.md",
    "docs/adr/0039-post-quantum-cryptography.md": "docs/archive/adr/0039-post-quantum-cryptography.md",
    "docs/adr/0040-local-first-bring-your-own-cloud.md": "docs/archive/adr/0040-local-first-bring-your-own-cloud.md",
    "docs/adr/0041-personal-data-storage.md": "docs/archive/adr/0041-personal-data-storage.md",
    "docs/adr/0042-economie-intelligence.md": "docs/archive/adr/0042-economie-intelligence.md",
    "docs/backend/README.md": "docs/archive/backend/README.md",
    "docs/backend/architecture.md": "docs/architecture/backend/architecture.md",
    "docs/backend/cost-audit-2026-12-28.md": "docs/validation/cost-audit-2026-12-28.md",
    "docs/backend/hr-legacy-ledger.json": "docs/operations/hr-legacy-ledger.json",
    "docs/backend/invest-cron-retirement.md": "docs/operations/invest-cron-retirement.md",
    "docs/backend/library-pilot-inventory.md": "docs/validation/library-pilot-inventory.md",
    "docs/backend/library-pilot-plan.md": "docs/plans/library-pilot.md",
    "docs/backend/library-provider-evidence.md": "docs/validation/library-provider-evidence.md",
    "docs/backend/library-sync-alternatives.md": "docs/validation/library-sync-alternatives.md",
    "docs/backend/library-sync-conformance.md": "docs/architecture/backend/library-sync-conformance.md",
    "docs/backend/phase0-managed-backend-inventory.json": "docs/validation/phase0-managed-backend-inventory.json",
    "docs/backend/phase0-managed-backend-inventory.md": "docs/validation/phase0-managed-backend-inventory.md",
    "docs/backend/supabase-decommission-matrix.json": "docs/operations/supabase-decommission-matrix.json",
    "docs/backend/supabase-decommission-runbook.md": "docs/operations/supabase-decommission-runbook.md",
    "docs/backend/supabase-migration-audit.md": "docs/architecture/backend/supabase-migration-audit.md",
    "docs/backend/supabase-migration.md": "docs/plans/supabase-migration.md",
    "docs/drafts/adr0035-linking-rehearsal.md": "docs/archive/drafts/adr0035-linking-rehearsal.md",
    "docs/drafts/identity-provider-comparison.md": "docs/archive/drafts/identity-provider-comparison.md",
    "docs/drafts/library-backend.md": "docs/archive/drafts/library-backend.md",
    "docs/plans/invest-expectation-data-sources.md": "docs/drafts/invest-expectation-data-sources.md",
    "docs/plans/invest-native.md": "docs/archive/plans/invest-native.md",
    "docs/review/personal-ai-capability-reuse.md": "docs/archive/review/personal-ai-capability-reuse.md"
}

REVERSE_RELOCATIONS = {new: old for old, new in RELOCATIONS.items()}
TEXT_SUFFIXES = {'.md', '.rs', '.dart', '.ts', '.sql', '.toml', '.py'}
SKIP_DIRS = {'.git', 'build', '.dart_tool', 'target', 'node_modules', 'third_party', '.gradle', '.build'}
SKIP_FILES = {'tool/doc_relocation.py', 'tool/doc_relocation_test.py'}
SKIP_PREFIXES = ('docs/archive/decision-inputs/',)
# Semantically rewritten post-move links that intentionally point at the new
# backend-architecture index rather than the archived mixed backend index.
PRESERVE_EXACT = {
    ('docs/architecture/backend/architecture.md', 'README.md'),
    ('docs/architecture/backend/supabase-migration-audit.md', 'README.md'),
}
EXTERNAL = re.compile(r'^(?:[a-z][a-z0-9+.-]*:|//)', re.IGNORECASE)
MD_LINK = re.compile(r'(?<!!)\[[^\]\n]*\]\(([^)\s]+)\)')
MD_WHOLE_LINK = re.compile(r'(?<!!)\[[^\]\n]*\]\([^)\n]+\)')


def posix(path):
    return str(PurePosixPath(path))


def norm(path):
    value = os.path.normpath(path).replace(os.sep, '/')
    return value[2:] if value.startswith('./') else value


def canonical_post_path(path):
    path = norm(path)
    return RELOCATIONS.get(path, path)


def canonical_pre_path(post_path):
    post_path = norm(post_path)
    return REVERSE_RELOCATIONS.get(post_path, post_path)


def split_fragment(target):
    if '#' in target:
        path, fragment = target.split('#', 1)
        return path, '#' + fragment
    return target, ''


def relpath(target, source_dir):
    return os.path.relpath(target, source_dir or '.').replace(os.sep, '/')


def resolve_target(source_path, target):
    """Return the post-migration target for a local pre-migration link target.

    source_path may be either the pre- or post-migration location of the file being
    rewritten. The returned path is relative to the post-migration source location.
    External, empty and same-page fragment targets return unchanged.
    """
    if not target or target.startswith('#') or EXTERNAL.match(target):
        return target
    raw_path, fragment = split_fragment(target)
    if not raw_path:
        return target
    if (norm(source_path), raw_path) in PRESERVE_EXACT:
        return target
    source_post = canonical_post_path(source_path)
    source_pre = canonical_pre_path(source_post)
    if raw_path.startswith('docs/'):
        pre_target = norm(raw_path)
        if pre_target not in RELOCATIONS:
            return target
        # Repository documentation uses root-style docs/... references in prose and
        # comments. Preserve that style instead of converting it into a misleading
        # relative path from an arbitrary source file.
        return RELOCATIONS[pre_target] + fragment
    pre_target = norm(str(PurePosixPath(source_pre).parent / raw_path))
    post_location_target = norm(str(PurePosixPath(source_post).parent / raw_path))
    # A file may be scanned before or after its own move. Prefer the pre-move
    # interpretation when it still lands inside docs/; otherwise interpret the
    # link from the post-move source so already rewritten links are idempotent.
    relocation_targets = set(RELOCATIONS.values())
    if pre_target in RELOCATIONS:
        resolved_target = pre_target
    elif post_location_target in relocation_targets:
        resolved_target = post_location_target
    elif pre_target.startswith('docs/'):
        resolved_target = pre_target
    elif post_location_target.startswith('docs/'):
        resolved_target = post_location_target
    else:
        return target
    source_moved = source_post != source_pre
    target_moved = resolved_target in RELOCATIONS
    if not source_moved and not target_moved:
        return target
    post_target = RELOCATIONS.get(resolved_target, resolved_target)
    new_target = relpath(post_target, str(PurePosixPath(source_post).parent))
    return new_target + fragment


def rewrite_markdown_links(source_path, text):
    changes = []

    def replace(match):
        target = match.group(1)
        new_target = resolve_target(source_path, target)
        if new_target != target:
            changes.append((target, new_target))
            return match.group(0).replace('(' + target + ')', '(' + new_target + ')', 1)
        return match.group(0)

    return MD_LINK.sub(replace, text), changes


def markdown_link_spans(text):
    return [m.span() for m in MD_WHOLE_LINK.finditer(text)]


def outside_spans(text, spans, start, end):
    return not any(start < span_end and end > span_start for span_start, span_end in spans)


def rewrite_bare_references(source_path, text):
    """Repair root-style and ../docs/ references outside Markdown link text.

    Markdown link targets are handled separately; skipping whole link spans preserves
    visible baseline source text in the frozen acceptance matrix.
    """
    if not RELOCATIONS:
        return text, []
    alternatives = '|'.join(re.escape(old) for old in sorted(RELOCATIONS, key=len, reverse=True))
    pattern = re.compile(r'(?<![\w.-])((?:\.\./)*)(' + alternatives + r')')
    if norm(source_path).startswith('docs/validation/'):
        return text, []
    spans = markdown_link_spans(text)
    changes = []

    def replace(match):
        if not outside_spans(text, spans, match.start(), match.end()):
            return match.group(0)
        prefix, old_root = match.groups()
        source_post = canonical_post_path(source_path)
        source_pre = canonical_pre_path(source_post)
        if prefix:
            pre_target = norm(str(PurePosixPath(source_pre).parent / (prefix + old_root)))
            post_target = RELOCATIONS.get(pre_target, RELOCATIONS.get(old_root, old_root))
            new = relpath(post_target, str(PurePosixPath(source_post).parent))
        else:
            new = RELOCATIONS[old_root]
        if new != prefix + old_root:
            changes.append((prefix + old_root, new))
        return new

    return pattern.sub(replace, text), changes


def rewrite_text(source_path, text):
    text, link_changes = rewrite_markdown_links(source_path, text)
    text, bare_changes = rewrite_bare_references(source_path, text)
    return text, link_changes + bare_changes


def iter_files(root):
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
        for name in filenames:
            path = Path(dirpath) / name
            if path.suffix in TEXT_SUFFIXES or name in {'AGENTS.md', 'README'}:
                yield path


def scan(root, apply=False):
    root = Path(root)
    results = []
    for path in sorted(iter_files(root)):
        try:
            text = path.read_text(encoding='utf-8')
        except (UnicodeDecodeError, OSError):
            continue
        rel = norm(str(path.relative_to(root)))
        if rel in SKIP_FILES or rel.startswith(SKIP_PREFIXES):
            continue
        new_text, changes = rewrite_text(rel, text)
        if changes:
            results.append({'path': rel, 'changes': changes})
            if apply and new_text != text:
                path.write_text(new_text, encoding='utf-8')
    return results


def line_count_check(root, snapshot_path):
    snapshot = json.loads(Path(snapshot_path).read_text(encoding='utf-8'))
    errors = []
    for old_path, info in snapshot.items():
        new_path = RELOCATIONS.get(old_path)
        if not new_path:
            continue
        path = Path(root) / new_path
        if not path.is_file():
            errors.append(f'missing archived ADR: {new_path}')
            continue
        lines = len(path.read_text(encoding='utf-8').splitlines())
        if lines != info['lines']:
            errors.append(f'line count changed for {new_path}: {info["lines"]} -> {lines}')
    return errors


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('mode', choices=['dry-run', 'apply', 'check'])
    parser.add_argument('--root', type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument('--line-snapshot', type=Path)
    args = parser.parse_args()
    results = scan(args.root, apply=args.mode == 'apply')
    changed_files = len(results)
    change_count = sum(len(r['changes']) for r in results)
    print(f'{args.mode}: {change_count} reference rewrite(s) in {changed_files} file(s)')
    if args.mode != 'check':
        for result in results:
            print(f"{result['path']}: {len(result['changes'])} rewrite(s)")
        return 0
    errors = []
    remaining = scan(args.root, apply=False)
    if remaining:
        errors.append('rewrite check is not clean: ' + ', '.join(r['path'] for r in remaining[:20]))
    if args.line_snapshot and args.line_snapshot.exists():
        errors.extend(line_count_check(args.root, args.line_snapshot))
    for error in errors:
        print(error)
    return int(bool(errors))


if __name__ == '__main__':
    raise SystemExit(main())
