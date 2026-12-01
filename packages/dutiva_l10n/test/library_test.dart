import 'dart:io';

import 'package:dutiva_l10n/library.dart';
import 'package:flutter_test/flutter_test.dart';

import 'invest_test.dart' show msgPairsIn, placeholders;

/// Every pair in Library's catalogue files.
List<(String, String)> _pairs() => [
  for (final f in Directory('lib/src/library').listSync().whereType<File>())
    ...msgPairsIn(f.readAsStringSync()),
];

final _emoji = RegExp(r'[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}]', unicode: true);

/// What Library never says (ADR-0028): that Dutiva can open, recover or
/// read what is kept, or that it offers content.
final _claims = RegExp(
  r'\bwe can (open|recover|read)\b|\bDutiva can (open|recover|read)\b|\bpassword reset\b(?! for)|'
  r'\bstream (movies|films)\b|\bDutiva peut (ouvrir|récupérer|lire)\b',
  caseSensitive: false,
);

void main() {
  final pairs = _pairs();

  test(
    'every pair has both languages, the same placeholders, no straight apostrophe in French',
    () {
      expect(pairs.length, greaterThan(100));
      for (final (en, fr) in pairs) {
        expect(en.trim(), isNotEmpty, reason: fr);
        expect(fr.trim(), isNotEmpty, reason: en);
        expect(placeholders(fr), placeholders(en), reason: en);
        expect(fr, isNot(contains("'")), reason: fr);
      }
    },
  );

  test('no emoji, and never a claim that Dutiva can open what is kept', () {
    for (final (en, fr) in pairs) {
      for (final s in [en, fr]) {
        expect(_emoji.hasMatch(s), isFalse, reason: s);
        expect(_claims.hasMatch(s), isFalse, reason: s);
      }
    }
  });

  test('every refusal the core names has words (error.rs, InvalidShelf)', () {
    final error = File('../../core/dutiva-core/src/error.rs').readAsStringSync();
    final doc = error.substring(
      error.indexOf('A Library change its rules refuse'),
      error.indexOf('InvalidShelf(String)'),
    );
    final codes = {
      for (final m in RegExp('`([a-z_]+)`').allMatches(doc))
        if (!m.group(1)!.endsWith('.rs')) m.group(1)!,
    }..remove('not_library');
    expect(codes, isNotEmpty);
    for (final c in codes) {
      expect(LibraryRules.codes, contains(c), reason: c);
    }
  });

  test(
    'every kind has its words, and the product has its French name (docs/brand/product-names.md)',
    () {
      const kinds = ['document', 'book', 'video', 'audio', 'image', 'other'];
      expect(LibraryShelf.kinds.keys, kinds);
      expect(LibraryShelf.kindOne.keys, kinds);
      expect(LibraryCommon.appName.fr, 'Dutiva Bibliothèque');
    },
  );
}
