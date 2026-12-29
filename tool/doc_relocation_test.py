#!/usr/bin/env python3
import json
import tempfile
from pathlib import Path
import unittest

from doc_relocation import line_count_check, resolve_target, rewrite_text


class DocRelocationTest(unittest.TestCase):
    def test_inbound_wiki_link_is_archive_relative(self):
        text = '[ADR-0001](../adr/0001-native-platform.md)'
        rewritten, changes = rewrite_text('docs/wiki/Architecture.md', text)
        self.assertEqual(rewritten, '[ADR-0001](../archive/adr/0001-native-platform.md)')
        self.assertEqual(len(changes), 1)

    def test_same_directory_old_adr_link_stays_stable(self):
        text = '[ADR-0018](0018-one-ai-pattern.md)'
        rewritten, changes = rewrite_text('docs/archive/adr/0001-native-platform.md', text)
        self.assertEqual(rewritten, text)
        self.assertEqual(changes, [])

    def test_archived_parent_relative_link_uses_post_move_depth(self):
        text = '[history](../validation/0001-platform-decision-history.md)'
        rewritten, changes = rewrite_text('docs/archive/adr/0001-native-platform.md', text)
        self.assertEqual(rewritten, '[history](../../validation/0001-platform-decision-history.md)')
        self.assertEqual(len(changes), 1)

    def test_target_move_is_part_of_relative_resolution(self):
        text = '[architecture](../backend/architecture.md)'
        rewritten, changes = rewrite_text('docs/archive/adr/0040-local-first-bring-your-own-cloud.md', text)
        self.assertEqual(rewritten, '[architecture](../../architecture/backend/architecture.md)')
        self.assertEqual(len(changes), 1)

    def test_fragment_is_preserved(self):
        text = '[ADR-0041](../adr/0041-personal-data-storage.md#exact-sync)'
        rewritten, _ = rewrite_text('docs/wiki/Core.md', text)
        self.assertEqual(rewritten, '[ADR-0041](../archive/adr/0041-personal-data-storage.md#exact-sync)')

    def test_external_url_is_unchanged(self):
        text = '[pinned](https://gitlab.example/group/repo/-/blob/abc/docs/adr/0001-native-platform.md)'
        rewritten, changes = rewrite_text('docs/wiki/Core.md', text)
        self.assertEqual(rewritten, text)
        self.assertEqual(changes, [])

    def test_visible_acceptance_source_text_is_not_rewritten(self):
        row = '| ADR-0001-L37 — [docs/adr/0001-native-platform.md#L37](../adr/0001-native-platform.md): excerpt | x |'
        rewritten, changes = rewrite_text('docs/validation/adr-final-acceptance.md', row)
        self.assertIn('[docs/adr/0001-native-platform.md#L37](../archive/adr/0001-native-platform.md)', rewritten)
        self.assertEqual(len(changes), 1)

    def test_root_style_source_comment_is_repaired(self):
        text = '// See docs/adr/0018-one-ai-pattern.md for the rule.'
        rewritten, changes = rewrite_text('core/dutiva-core/src/assistant.rs', text)
        self.assertEqual(rewritten, '// See docs/archive/adr/0018-one-ai-pattern.md for the rule.')
        self.assertEqual(len(changes), 1)

    def test_relative_root_style_source_comment_is_repaired(self):
        text = '// See ../../../docs/adr/0018-one-ai-pattern.md for the rule.'
        rewritten, changes = rewrite_text('core/dutiva-core/src/assistant.rs', text)
        self.assertEqual(rewritten, '// See ../../../docs/archive/adr/0018-one-ai-pattern.md for the rule.')
        self.assertEqual(len(changes), 1)

    def test_line_count_check(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            archived = root / 'docs/archive/adr'
            archived.mkdir(parents=True)
            (archived / '0001-native-platform.md').write_text('one\ntwo\n')
            snapshot = root / 'snapshot.json'
            snapshot.write_text(json.dumps({'docs/adr/0001-native-platform.md': {'lines': 2}}))
            self.assertEqual(line_count_check(root, snapshot), [])
            (archived / '0001-native-platform.md').write_text('one\n')
            self.assertEqual(len(line_count_check(root, snapshot)), 1)

    def test_unmoved_same_directory_link_is_not_normalized(self):
        text = '[validation](../validation/0008-browser-own-transport.md)'
        rewritten, changes = rewrite_text('docs/validation/implementation-log.md', text)
        self.assertEqual(rewritten, text)
        self.assertEqual(changes, [])

    def test_validation_inline_baseline_path_is_not_rewritten(self):
        text = 'Visible source paths such as `docs/adr/0001-native-platform.md#L37` are baseline metadata.'
        rewritten, changes = rewrite_text('docs/validation/adr-final-acceptance.md', text)
        self.assertEqual(rewritten, text)
        self.assertEqual(changes, [])

    def test_correct_post_move_same_directory_link_is_idempotent(self):
        rewritten, changes = rewrite_text('docs/plans/supabase-migration.md', '[pilot](library-pilot.md)')
        self.assertEqual(rewritten, '[pilot](library-pilot.md)')
        self.assertEqual(changes, [])

    def test_semantic_backend_index_links_are_preserved(self):
        for source in (
            'docs/architecture/backend/architecture.md',
            'docs/architecture/backend/supabase-migration-audit.md',
        ):
            rewritten, changes = rewrite_text(source, '[Backend architecture index](README.md)')
            self.assertEqual(rewritten, '[Backend architecture index](README.md)')
            self.assertEqual(changes, [])


if __name__ == '__main__':
    unittest.main()
