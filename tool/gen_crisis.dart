// gen_crisis: the core's crisis-detection data, exported for the server.
//
//   dart run tool/gen_crisis.dart          writes the export
//   dart run tool/gen_crisis.dart --check  fails if it is out of date
//
// Source: core/dutiva-core/src/data/crisis.json, the core's own data
// (ADR-0005, decision 3), which `dutiva_core::safety` reads: the
// normalization tables, the self-harm and harm-to-others patterns in the
// server's ECMA dialect, the thread window and the recall set.
// Output: core/dutiva-core/export/crisis.json — what the Wellness server
// will load so its detectCrisis and the core's answer alike, including
// the exported contract cases.
//
// The cases' expected signals are the core's own: this runs the core's
// `crisis_cases` example (`cargo run`, feature `safety` only — pure
// Rust, no store) and fails when its answers differ from the source's
// declared ones. No third implementation lives here.

import 'dart:convert';
import 'dart:io';

const source = 'core/dutiva-core/src/data/crisis.json';
const output = 'core/dutiva-core/export/crisis.json';

void main(List<String> args) {
  final check = args.contains('--check');
  final data = jsonDecode(File(source).readAsStringSync()) as Map<String, dynamic>;
  final problems = problemsOf(data);
  if (problems.isNotEmpty) {
    stderr.writeln('gen_crisis: $source has ${problems.length} problem(s):');
    for (final p in problems) {
      stderr.writeln('  $p');
    }
    exit(1);
  }
  final cases = coreSignals(data);
  final text = '${const JsonEncoder.withIndent('  ').convert(exportOf(data, cases))}\n';
  final file = File(output);
  final current = file.existsSync() ? file.readAsStringSync().replaceAll('\r\n', '\n') : null;
  if (current == text) {
    if (check) stdout.writeln('gen_crisis: up to date');
    return;
  }
  if (check) {
    stderr.writeln('gen_crisis: $output is out of date; run `dart run tool/gen_crisis.dart`');
    exit(1);
  }
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(text);
  stdout.writeln('gen_crisis: wrote $output');
}

/// The recall set with the core's own answers, from the `safety`-only
/// build (the export must not outlive a rule change). Fails the run when
/// the rule disagrees with the declared cases — the source is the
/// contract.
List<Map<String, dynamic>> coreSignals(Map<String, dynamic> data) {
  final run = Process.runSync('cargo', [
    'run', '-q', '-p', 'dutiva-core',
    '--no-default-features', '--features', 'safety',
    '--example', 'crisis_cases',
  ]);
  if (run.exitCode != 0) {
    stderr.writeln('gen_crisis: the core did not answer (cargo run failed):\n${run.stderr}');
    exit(1);
  }
  // The example answers positionally, booleans only: inputs would mangle
  // through a non-UTF-8 console, so the export keeps them from the source.
  final got = (jsonDecode(run.stdout as String) as List).cast<List>();
  final cases = (data['cases'] as List).cast<Map<String, dynamic>>();
  if (got.length != cases.length) {
    stderr.writeln('gen_crisis: the core returned ${got.length} cases, the data declares ${cases.length}');
    exit(1);
  }
  final out = <Map<String, dynamic>>[];
  for (var i = 0; i < cases.length; i++) {
    final declared = cases[i];
    final (selfHarm, others) = (got[i][0] as bool, got[i][1] as bool);
    if (declared['self_harm'] != selfHarm || declared['others'] != others) {
      stderr.writeln(
        'gen_crisis: case ${jsonEncode(declared['in'])} is declared '
        '{"self_harm": ${declared['self_harm']}, "others": ${declared['others']}} '
        'but the rule answers {"self_harm": $selfHarm, "others": $others} '
        '— fix the data or the rule, not the export',
      );
      exit(1);
    }
    out.add({'in': declared['in'], 'self_harm': selfHarm, 'others': others});
  }
  return out;
}

bool single(String? s) => s != null && s.runes.length == 1;

List<String> problemsOf(Map<String, dynamic> data) {
  final bad = <String>[];
  if (data['v'] != 1) bad.add('version ${data['v']}');
  final window = data['window'];
  if (window is! int || window < 1 || window > 20) bad.add('window $window is not a small count');
  final seen = <String>{};
  for (final kind in ['self', 'others']) {
    final pats = data[kind];
    if (pats is! List || pats.isEmpty) {
      bad.add('$kind has no patterns');
      continue;
    }
    for (final p in pats) {
      if (p is! String || p.trim().isEmpty) {
        bad.add('$kind holds an empty pattern');
      } else if (!seen.add(p)) {
        bad.add('$kind repeats a pattern');
      }
    }
  }
  final norm = data['normalize'] as Map<String, dynamic>?;
  if (norm == null) {
    bad.add('normalize is missing');
  } else {
    for (final key in ['strip', 'apostrophes']) {
      final list = norm[key];
      if (list is! List || list.isEmpty || !list.every((c) => single(c as String?))) {
        bad.add('normalize.$key must be single characters');
      }
    }
    final leet = norm['leet'];
    if (leet is! Map ||
        leet.isEmpty ||
        !leet.entries.every((e) => single(e.key as String?) && single(e.value as String?))) {
      bad.add('normalize.leet must map single characters to single characters');
    }
    if (norm['collapse_pattern'] is! String) bad.add('normalize.collapse_pattern is missing');
  }
  final cases = data['cases'];
  if (cases is! List || cases.isEmpty) {
    bad.add('the recall set is empty');
  } else {
    for (final c in cases) {
      if (c is! Map || c['in'] is! String || c['self_harm'] is! bool || c['others'] is! bool) {
        bad.add('a case is not {in, self_harm, others}');
      }
    }
  }
  return bad;
}

/// The export is self-describing: a TypeScript matcher needs only this
/// file — the matching dialect and letter class in words, the
/// normalization tables, the patterns, the window, and the cases with
/// the core's answers.
Map<String, dynamic> exportOf(Map<String, dynamic> data, List<Map<String, dynamic>> cases) => {
      'v': data['v'],
      'generated': 'by tool/gen_crisis.dart from $source; do not edit',
      'rule': {
        'signal': 'crisis_signal(text) → { self_harm, others }: test every pattern of self/others '
            'against the raw text AND its normalized form, i-flagged; a match anywhere sets the flag. '
            'thread_crisis(recent) is a signal in any of the last `window` texts.',
        'match': data['match'],
        'letters': data['letters'],
        'normalize': data['normalize'],
      },
      'window': data['window'],
      'self': data['self'],
      'others': data['others'],
      'cases': cases,
    };
