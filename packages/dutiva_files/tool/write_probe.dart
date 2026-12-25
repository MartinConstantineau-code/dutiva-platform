// Validation probe: writes one short sensitive string through the real
// owner-only implementation so disposable filesystem harnesses can inspect
// the result. Not an app API.
import 'dart:io';

import 'package:dutiva_files/dutiva_files.dart';

Future<void> main(List<String> args) async {
  if (args.length == 2 && args[0] == '--check') {
    final type = await FileSystemEntity.type(args[1], followLinks: false);
    stdout.writeln('type:$type');
    return;
  }
  if (args.length != 1) {
    stderr.writeln('usage: write-probe [--check] PATH');
    exitCode = 64;
    return;
  }
  try {
    await writeOwnerOnlyString(args[0], 'secret');
    stdout.writeln('ok');
  } on Object catch (error) {
    stdout.writeln('error:${error.runtimeType}');
    exitCode = 2;
  }
}
