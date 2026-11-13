import 'dart:io';

/// Runs `dart format` (width 100) over generated Dart, so the output is
/// exactly what the repo's format check expects (as gen_tokens does).
String formatDart(String code) {
  final dir = Directory.systemTemp.createTempSync('gen_mira');
  try {
    final file = File('${dir.path}/art.g.dart')..writeAsStringSync(code);
    final r = Process.runSync('dart', [
      'format',
      '--page-width',
      '100',
      file.path,
    ], runInShell: Platform.isWindows);
    if (r.exitCode != 0) throw StateError('dart format failed: ${r.stderr}${r.stdout}');
    return file.readAsStringSync().replaceAll('\r\n', '\n');
  } finally {
    dir.deleteSync(recursive: true);
  }
}
