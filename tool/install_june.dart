// Installs June's voice files into the Wellness app's private storage on
// a connected device/emulator — debugging only (docs/wiki/Voice.md).
//
//   dart run tool/install_june.dart <assets-dir>
//
// <assets-dir> is a `tool/pocket_voice --out` directory holding
// config.json, model.safetensors, tokenizer.json and
// june-pocket.safetensors. The files never enter the APK or git: they go
// over adb to a shell-visible staging dir, then `run-as` (the app must be
// a debuggable build) copies them into the app's files dir where
// june_voice.dart looks for them. The engine still hash-checks every file
// against approved.rs before it loads.
//
// The signed download for real members is later work and stays out.

import 'dart:io';

const pkg = 'ca.dutiva.wellness';
const staging = '/data/local/tmp/june-voice';
const files = ['config.json', 'model.safetensors', 'tokenizer.json', 'june-pocket.safetensors'];

Future<int> sh(List<String> args) async {
  final p = await Process.start('adb', args, mode: ProcessStartMode.inheritStdio);
  return p.exitCode;
}

Future<void> main(List<String> args) async {
  if (args.length != 1) {
    stderr.writeln('usage: dart run tool/install_june.dart <assets-dir>');
    exit(64);
  }
  final dir = Directory(args[0]);
  for (final f in files) {
    if (!File('${dir.path}${Platform.pathSeparator}$f').existsSync()) {
      stderr.writeln('missing $f in ${dir.path} (a tool/pocket_voice --out dir)');
      exit(66);
    }
  }
  if (await sh(['shell', 'mkdir', '-p', staging]) != 0) exit(1);
  for (final f in files) {
    if (await sh(['push', '${dir.path}${Platform.pathSeparator}$f', '$staging/$f']) != 0) {
      exit(1);
    }
  }
  // run-as needs a debuggable build; files/ is its app-private dir. adb
  // joins argv without quoting, so the whole line is one shell arg.
  final rc = await sh([
    'shell',
    "run-as $pkg sh -c 'mkdir -p files/june-voice && cp $staging/* files/june-voice/ && "
        "chmod 600 files/june-voice/* && ls -l files/june-voice'",
  ]);
  await sh(['shell', 'rm', '-rf', staging]);
  if (rc != 0) {
    stderr.writeln('run-as failed — install a debug build of $pkg first');
    exit(1);
  }
  stdout.writeln('June installed into $pkg app-private files/june-voice/');
}
