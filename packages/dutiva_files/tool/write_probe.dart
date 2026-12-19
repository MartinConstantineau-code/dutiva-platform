// Validation probe: writes one short sensitive string through the real
// owner-only implementation so disposable filesystem harnesses can inspect
// the result. Not an app API.
import 'dart:io';

import 'package:dutiva_files/dutiva_files.dart';

Future<void> main(List<String> args) async {
  if (args.length != 1) {
    stderr.writeln('usage: write-probe PATH');
    exitCode = 64;
    return;
  }
  try {
    await writeOwnerOnlyString(args[0], 'secret', flush: true);
    stdout.writeln('ok');
  } on Object catch (error) {
    stdout.writeln('error:${error.runtimeType}');
    exitCode = 2;
  }
}
