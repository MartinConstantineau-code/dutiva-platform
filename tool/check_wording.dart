// check_wording: the wording rules every app's strings keep (the wording
// audit of 2026-12-01). It reads every Msg('English', 'French') in the
// catalogues and the apps and fails when one breaks a rule:
//
// - the crisis line is "9-8-8" (non-breaking hyphens), never "988";
// - apostrophes are curly (’), in both languages;
// - French puts no space before ? ! or ; (colons keep theirs);
// - French uses no point médian ("connecté·e"): reword so it's neutral;
// - French says "compétence", not "juridiction", for a province or the
//   federal system;
// - no "steps aside", "web app" or "(blank: …)" hints, and no
//   "goes to no model";
// - "No documents yet." in the plural, never "No document yet.".
//
//   dart run tool/check_wording.dart
//
// Pure dart:io, so CI runs it without Flutter.

import 'dart:io';

/// Where strings live: the shared catalogues, each app, each package.
const _roots = ['packages', 'apps'];

/// The nouns an empty list names; "No task yet." reads translated.
const _countable = [
  'document', 'task', 'plan', 'step', 'workflow', 'run', 'entity', 'party', 'account', //
  'deal', 'commitment', 'call', 'holding', 'filing', 'conversation', 'company', 'contact',
  'opportunity', 'draft', 'campaign', 'release', 'outlet', 'pitch', 'list', 'feed', 'brief',
  'keyword', 'prompt', 'entry', 'version', 'decision', 'shareholder', 'check-up', 'approval',
];

final _rules = <(String, bool Function(String en, String fr))>[
  ('the crisis line is 9‑8‑8, not 988', (en, fr) => _bare988.hasMatch(en) || _bare988.hasMatch(fr)),
  ('use a curly apostrophe (’)', (en, fr) => _straight.hasMatch(en) || _straight.hasMatch(fr)),
  ('no space before ? ! ; in French', (en, fr) => _spaceBefore.hasMatch(fr)),
  ('no point médian in French: reword so it’s neutral', (en, fr) => _median.hasMatch(fr)),
  ('“compétence”, not “juridiction”', (en, fr) => fr.toLowerCase().contains('juridiction')),
  ('no “steps aside”', (en, fr) => en.contains('steps aside')),
  ('no “web app”: the app is the web app', (en, fr) => en.toLowerCase().contains('web app')),
  ('say “leave blank for …”', (en, fr) => en.contains('(blank:') || en.startsWith('Blank:')),
  ('say “never goes to a model”', (en, fr) => en.contains('goes to no model')),
  ('empty lists in the plural (“No tasks yet.”)', (en, fr) => _singularEmpty.hasMatch(en)),
];

final _bare988 = RegExp(r'(?<![\d‑-])988(?!\d)');
final _straight = RegExp(r"[A-Za-zÀ-ÿ}]'[A-Za-zÀ-ÿ]");
final _spaceBefore = RegExp(r'\S[   ]+[?!;]');
final _median = RegExp(r'[a-zà-ÿ]·[a-zà-ÿ]');
final _singularEmpty = RegExp('^No (${_countable.join('|')})( [a-z]+)? yet\\b');

void main() {
  final problems = <String>[];
  var n = 0;
  for (final root in _roots) {
    for (final f in Directory(root).listSync(recursive: true).whereType<File>()) {
      final p = f.path;
      if (!p.endsWith('.dart') || p.contains('/test/') || p.contains('/build/')) continue;
      if (p.contains('.dart_tool') || p.contains('/rust/') || p.contains('frb_generated')) continue;
      final s = f.readAsStringSync();
      if (!s.contains('Msg(')) continue;
      for (final (line, en, fr) in _pairs(s)) {
        n++;
        for (final (why, broken) in _rules) {
          if (broken(en, fr)) problems.add('$p:$line: $why\n    $en\n    $fr');
        }
      }
    }
  }
  problems.addAll(_launcherNames());
  if (problems.isEmpty) {
    stdout.writeln('check_wording: $n strings keep the wording rules');
    return;
  }
  stderr.writeln(problems.join('\n'));
  stderr.writeln('check_wording: ${problems.length} problems in $n strings');
  exitCode = 1;
}

/// Each app's launcher name (`app_name`, in `values` and `values-fr`)
/// matches the `appName` its catalogue gives in each language.
List<String> _launcherNames() {
  final problems = <String>[];
  for (final app in Directory('apps').listSync().whereType<Directory>()) {
    final res = '${app.path}/android/app/src/main/res';
    final name = app.path.split('/').last;
    final common = File('packages/dutiva_l10n/lib/src/$name/common.dart');
    if (!File('$res/values/strings.xml').existsSync() || !common.existsSync()) continue;
    final s = common.readAsStringSync();
    final at = s.indexOf('static const appName = Msg(');
    if (at < 0) continue;
    final (_, en, fr) = _pairs(s.substring(at)).first;
    for (final (dir, want) in [('values', en), ('values-fr', fr)]) {
      final xml = File('$res/$dir/strings.xml');
      final got = xml.existsSync()
          ? RegExp(r'<string name="app_name">([^<]*)</string>')
                .firstMatch(xml.readAsStringSync())
                ?.group(1)
          : null;
      if (got != want) problems.add('${xml.path}: app_name is "$got", the catalogue says "$want"');
    }
  }
  return problems;
}

/// Every Msg('…', '…') in [s]: its line, English and French.
Iterable<(int, String, String)> _pairs(String s) sync* {
  for (final m in RegExp(r'(?<![\w.])Msg\(').allMatches(s)) {
    final a = _strings(s, m.end);
    if (a == null) continue;
    final j = _skip(s, a.$2);
    if (j >= s.length || s[j] != ',') continue;
    final b = _strings(s, j + 1);
    if (b == null) continue;
    yield ('\n'.allMatches(s.substring(0, m.start)).length + 1, a.$1, b.$1);
  }
}

int _skip(String s, int i) {
  while (i < s.length) {
    if (s[i].trim().isEmpty) {
      i++;
    } else if (s.startsWith('//', i)) {
      final e = s.indexOf('\n', i);
      i = e < 0 ? s.length : e + 1;
    } else if (s.startsWith('/*', i)) {
      final e = s.indexOf('*/', i);
      i = e < 0 ? s.length : e + 2;
    } else {
      break;
    }
  }
  return i;
}

/// One string literal, or adjacent ones, at [i]: its text and the index
/// after it; null when there is none.
(String, int)? _strings(String s, int i) {
  final out = StringBuffer();
  var found = false;
  while (true) {
    i = _skip(s, i);
    if (i >= s.length) break;
    var raw = false;
    if (s[i] == 'r' && i + 1 < s.length && (s[i + 1] == "'" || s[i + 1] == '"')) {
      raw = true;
      i++;
    }
    if (s[i] != "'" && s[i] != '"') break;
    final q = s[i];
    i++;
    while (i < s.length && s[i] != q) {
      if (s[i] == r'\' && !raw) {
        final c = s[i + 1];
        i += 2;
        switch (c) {
          case 'n':
            out.write('\n');
          case 'u':
            if (s[i] == '{') {
              final e = s.indexOf('}', i);
              out.writeCharCode(int.parse(s.substring(i + 1, e), radix: 16));
              i = e + 1;
            } else {
              out.writeCharCode(int.parse(s.substring(i, i + 4), radix: 16));
              i += 4;
            }
          default:
            out.write(c);
        }
      } else {
        out.write(s[i]);
        i++;
      }
    }
    i++;
    found = true;
  }
  return found ? (out.toString(), i) : null;
}
