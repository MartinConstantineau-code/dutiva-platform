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

/// A word unit for respell boundaries (the core's `word_unit`): ASCII
/// letters, digits and `_`, combining marks U+0300–U+036F, a surrogate
/// half (part of some character), or any Unicode *alphabetic* or
/// *number* character — `\p{Alphabetic}\p{N}`, which is what Rust's
/// `char::is_alphanumeric` counts; never an apostrophe or hyphen.
/// `\p{L}\p{N}` would undercount: `Other_Alphabetic` vowel marks
/// (Hebrew points, Arabic vowels, Indic signs) bound a word too.
bool _wordUnit(int u) {
  if (u < 0x80) {
    final c = String.fromCharCode(u);
    return RegExp(r'[0-9A-Za-z_]').hasMatch(c);
  }
  if (u >= 0x300 && u <= 0x36f) return true;
  if (u >= 0xd800 && u <= 0xdfff) return true;
  return RegExp(r'[\p{Alphabetic}\p{N}]', unicode: true).hasMatch(String.fromCharCode(u));
}

List<int> _folded(String s) => [
      for (final u in s.codeUnits) u >= 0x41 && u <= 0x5a ? u + 0x20 : u,
    ];

/// The core's `respell_text`: whole-word respelling, ASCII case-blind,
/// longest at one position, the earlier match wins on overlap, matching
/// resumes after the match. Kept in step by `the_export_cases_hold`.
String _respellText(String text, List<List<String>> pairs) {
  final hay = text.codeUnits;
  final folded = _folded(text);
  final found = <({int d, int dl, List<int> said})>[];
  for (final p in pairs) {
    final w = _folded(p[0]);
    if (w.isEmpty) continue;
    final s = p[1].codeUnits;
    var i = 0;
    while (i + w.length <= hay.length) {
      var hit = true;
      for (var j = 0; j < w.length; j++) {
        if (folded[i + j] != w[j]) {
          hit = false;
          break;
        }
      }
      final bounded = (i > 0 && _wordUnit(hay[i - 1])) ||
          (i + w.length < hay.length && _wordUnit(hay[i + w.length]));
      if (hit && !bounded) {
        found.add((d: i, dl: w.length, said: s));
        i += w.length;
      } else {
        i++;
      }
    }
  }
  found.sort((a, b) => a.d != b.d ? a.d - b.d : b.dl - a.dl);
  final kept = <({int d, int dl, List<int> said})>[];
  for (final r in found) {
    if (kept.isEmpty || r.d >= kept.last.d + kept.last.dl) kept.add(r);
  }
  final out = List<int>.of(hay);
  for (final r in kept.reversed) {
    out.replaceRange(r.d, r.d + r.dl, r.said);
  }
  return String.fromCharCodes(out);
}

/// The cases the server is checked against: each `[in, out]` pair is
/// `respell_text` for the language, computed here and verified against
/// the core by its `the_export_cases_hold` test — a port that drifts
/// fails one side or the other.
List<List<String>> _respellCases(List<List<String>> respell) {
  const inputs = [
    'Ask Mira.',
    'Mirage is not Mira.',
    "Mira's voice",
    'ask mira or MIRA',
    '(Mira), then…',
    'plain text',
    // An accented or other Unicode letter beside the word still bounds
    // it (é and Ω are \p{Alphabetic}), so these stay written.
    'éMira',
    'ΩMira',
    'Mira2',
    // Apostrophes and hyphens never bound a word.
    "Mira's",
    'Mira-chan',
    'MIRA',
    // A mark that \p{Alphabetic} counts but \p{L} misses (Hebrew
    // sheva, U+05B0, is Other_Alphabetic): it still bounds the word.
    'Miraְ', // 'Mira' + U+05B0 HEBREW POINT SHEVA — stays written
  ];
  return [for (final i in inputs) [i, _respellText(i, respell)]];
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
    'respell_cases':
        '[in, out]: respell_text(text, lang) — whole words only, ASCII case ignored, '
        'punctuation preserved, longest match first, earlier match wins on overlap.',
    for (final lang in langs)
      lang: {
        'say_as': pairs('say_as', lang),
        'respell': pairs('respell', lang),
        'lexicon': pairs('lexicon', lang),
        'respell_cases': _respellCases(pairs('respell', lang)),
      },
  };
}
