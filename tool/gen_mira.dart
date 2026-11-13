// gen_mira: Mira's still artwork, from its generators, for the Wellness app.
//
//   dart run tool/gen_mira.dart                    writes the generated files
//   dart run tool/gen_mira.dart --check            fails if any is out of date
//   dart run tool/gen_mira.dart --parity=<page>    compares the goldens with the
//                                                  prototype's built page
//
// Sources: tool/mira/*.dart (a line-for-line port of the Mira handoff's
// avatar/build.py, face.py and room.py, 2026-11-12; original artwork, no
// third-party art) and packages/dutiva_design/tokens/mira.json (every colour).
// Outputs:
//   packages/dutiva_mira/lib/src/art.g.dart   the scene tree the painter draws
//   packages/dutiva_mira/art/room.svg          golden: svg#bg, day palette
//   packages/dutiva_mira/art/figure.svg        golden: svg#art, day palette
//
// --parity reads the prototype's dist/index.html as text (nothing in it is
// run), extracts svg#bg and svg#art, applies the port spec's two
// normalisations (hex colours lower-cased with #rgb expanded; the 13
// gradients nothing references removed, each with its line) and requires
// the goldens to equal them byte for byte.

import 'dart:io';

import 'mira/figure.dart';
import 'mira/format.dart';
import 'mira/palette.dart';
import 'mira/scene.dart';

const _pkg = 'packages/dutiva_mira';
const roomGolden = '$_pkg/art/room.svg';
const figureGolden = '$_pkg/art/figure.svg';
const artDart = '$_pkg/lib/src/art.g.dart';

void main(List<String> args) {
  final check = args.contains('--check');
  final parity = args
      .where((a) => a.startsWith('--parity='))
      .map((a) => a.substring('--parity='.length))
      .firstOrNull;
  final tokens = MiraTokens.read();
  final drawings = buildDrawings();
  final outputs = <String, String>{
    roomGolden: '${resolveDay(drawings.room, tokens)}\n',
    figureGolden: '${resolveDay(drawings.figure, tokens)}\n',
    if (parity == null) artDart: buildArtDart(drawings, tokens, format: formatDart),
  };
  if (parity != null) {
    exit(checkParity(parity, outputs[roomGolden]!, outputs[figureGolden]!) ? 0 : 1);
  }
  var stale = 0;
  for (final MapEntry(key: path, value: text) in outputs.entries) {
    final file = File(path);
    final current = file.existsSync() ? file.readAsStringSync().replaceAll('\r\n', '\n') : null;
    if (current == text) continue;
    if (check) {
      stderr.writeln('gen_mira: $path is out of date; run `dart run tool/gen_mira.dart`');
      stale++;
    } else {
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(text);
      stdout.writeln('gen_mira: wrote $path');
    }
  }
  if (stale > 0) exit(1);
  if (check) stdout.writeln('gen_mira: up to date');
}

/// The SVG text with every colour reference (`"@name"`, `"@name*f"`)
/// resolved to its day value, `#rrggbb`.
String resolveDay(String svg, MiraTokens tokens) => svg.replaceAllMapped(
  RegExp(r'"(@[A-Za-z0-9]+(?:\*[0-9.]+)?)"'),
  (m) => '"${tokens.resolveDay(m[1]!)}"',
);

/// The gradients the prototype defines and nothing references (port spec,
/// section 5.4).
const unusedGradients = [
  'gSkin', 'gSkinV', 'gHair', 'gHairF', 'gCard', 'gSleeve', 'gTrou', //
  'gChair', 'gChairD', 'gBlush', 'gLight', 'gLeaf', 'gDark',
];

/// One svg element of the built page, by id, as written.
String extractSvg(String page, String id) {
  final start = page.indexOf('<svg id="$id"');
  if (start < 0) throw FormatException('no svg#$id in the page');
  final end = page.indexOf('</svg>', start);
  return page.substring(start, end + '</svg>'.length);
}

/// The port spec's two normalisations, and nothing else.
String normalise(String svg) {
  var out = svg.replaceAllMapped(RegExp(r'="#([0-9A-Fa-f]{6}|[0-9A-Fa-f]{3})"'), (m) {
    var h = m[1]!.toLowerCase();
    if (h.length == 3) h = h.split('').map((c) => '$c$c').join();
    return '="#$h"';
  });
  for (final id in unusedGradients) {
    final lines = out.split('\n');
    final kept = lines
        .where((l) => !RegExp('^<(linear|radial)Gradient id="$id"[ >]').hasMatch(l))
        .toList();
    if (kept.length != lines.length - 1 && out.contains('id="$id"')) {
      throw FormatException('gradient $id is not on a line of its own');
    }
    out = kept.join('\n');
  }
  return out;
}

bool checkParity(String pagePath, String room, String figure) {
  final page = File(pagePath).readAsStringSync();
  if (page.contains('\r')) stderr.writeln('gen_mira: the page has CR characters');
  var ok = true;
  for (final (id, golden, name) in [('bg', room, roomGolden), ('art', figure, figureGolden)]) {
    final want = '${normalise(extractSvg(page, id))}\n';
    if (want == golden) {
      stdout.writeln('gen_mira: $name equals the prototype\'s svg#$id (${golden.length} bytes)');
      continue;
    }
    ok = false;
    var i = 0;
    while (i < want.length && i < golden.length && want[i] == golden[i]) {
      i++;
    }
    final line = '\n'.allMatches(golden.substring(0, i)).length + 1;
    String around(String s) =>
        s.substring((i - 60).clamp(0, s.length), (i + 60).clamp(0, s.length));
    stderr
      ..writeln('gen_mira: $name differs from the prototype\'s svg#$id at byte $i (line $line)')
      ..writeln('  prototype: ${around(want)}')
      ..writeln('  golden:    ${around(golden)}');
  }
  return ok;
}
