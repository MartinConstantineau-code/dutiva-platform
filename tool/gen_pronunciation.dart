// gen_pronunciation: the core's pronunciation data, exported for the server.
//
//   dart run tool/gen_pronunciation.dart          writes the export
//   dart run tool/gen_pronunciation.dart --check  fails if it is out of date
//
// Source: core/dutiva-core/src/data/pronunciation.json, the core's own data
// (ADR-0004, decision 7), which `dutiva_core::pronounce` reads: written
// forms said in words (`say_as`), respellings for a generated voice and a
// lexicon in IPA, each entry in English and French.
// Output: core/dutiva-core/export/pronunciation.json, per language, which
// Wellness's `portal-voice` reads so June says "Mira" and 9-8-8 the way the
// apps do. No espeak-ng anywhere (GPLv3): the lexicon is written by hand.
//
// The source is checked as the core checks it (`pronounce::problems`): no
// empty or repeated word within a kind, both languages present (a
// respelling may leave one as written, `null`).

import 'dart:convert';
import 'dart:io';

const source = 'core/dutiva-core/src/data/pronunciation.json';
const output = 'core/dutiva-core/export/pronunciation.json';
const langs = ['en', 'fr'];

void main(List<String> args) {
  final check = args.contains('--check');
  final data = jsonDecode(File(source).readAsStringSync()) as Map<String, dynamic>;
  final problems = problemsOf(data);
  if (problems.isNotEmpty) {
    stderr.writeln('gen_pronunciation: $source has ${problems.length} problem(s):');
    for (final p in problems) {
      stderr.writeln('  $p');
    }
    exit(1);
  }
  final text = '${const JsonEncoder.withIndent('  ').convert(exportOf(data))}\n';
  final file = File(output);
  final current = file.existsSync() ? file.readAsStringSync().replaceAll('\r\n', '\n') : null;
  if (current == text) {
    if (check) stdout.writeln('gen_pronunciation: up to date');
    return;
  }
  if (check) {
    stderr.writeln(
      'gen_pronunciation: $output is out of date; run `dart run tool/gen_pronunciation.dart`',
    );
    exit(1);
  }
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(text);
  stdout.writeln('gen_pronunciation: wrote $output');
}

List<Map<String, dynamic>> entries(Map<String, dynamic> data, String kind) =>
    ((data[kind] as Map<String, dynamic>)['entries'] as List).cast<Map<String, dynamic>>();

/// The word an entry is about: `written` for say-as, `word` otherwise.
String keyOf(Map<String, dynamic> e) => (e['written'] ?? e['word']) as String;

List<String> problemsOf(Map<String, dynamic> data) {
  final bad = <String>[];
  if (data['v'] != 1) bad.add('version ${data['v']}');
  for (final kind in ['say_as', 'respell', 'lexicon']) {
    final seen = <String>{};
    for (final e in entries(data, kind)) {
      final key = keyOf(e);
      if (key.trim().isEmpty) bad.add('$kind: an empty word');
      if (!seen.add(key)) bad.add('$kind: $key twice');
      for (final lang in langs) {
        final said = e[lang] as String?;
        if (said == null && kind == 'respell') continue;
        if (said == null || said.trim().isEmpty) bad.add('$kind: $key is blank in $lang');
      }
    }
  }
  return bad;
}

/// Per language, the pairs in the source's order; a respelling a language
/// leaves as written is not listed in it.
Map<String, dynamic> exportOf(Map<String, dynamic> data) {
  List<List<String>> pairs(String kind, String lang) => [
    for (final e in entries(data, kind))
      if (e[lang] != null) [keyOf(e), e[lang] as String],
  ];
  return {
    'v': 1,
    'generated': 'by tool/gen_pronunciation.dart from $source; do not edit',
    'french': 'a language tag of fr, or fr- or fr_ and a region, in any case; any other tag is en',
    'kinds': {
      'say_as':
          'written form, said form: every voice says the said form; captions keep the written one. '
          'Matches are found in the caption from the start; one overlapping an earlier match stays written.',
      'respell': 'word, respelling: given to a generated voice in place of the word; never shown.',
      'lexicon': "word, IPA: the word's sounds, for a track builder that times phones.",
    },
    for (final lang in langs)
      lang: {
        'say_as': pairs('say_as', lang),
        'respell': pairs('respell', lang),
        'lexicon': pairs('lexicon', lang),
      },
  };
}
