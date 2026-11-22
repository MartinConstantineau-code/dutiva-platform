// june_web: puts June's own three files in the Wellness web app
// (apps/wellness/web/june/files/), where her browser worker fetches them
// (ADR-0004, the web's parity). Her weights are not copied: the browser
// downloads them from Kyutai at the pinned revision, the file
// approved.rs names as `upstream_weights_sha256`.
//
//   dart run tool/june_web.dart <a tool/pocket_voice --out dir>
//   dart run tool/june_web.dart --clear
//
// Every file is checked by SHA-256 against the recipe the engine compiles
// in (core/dutiva-speech/src/approved.rs) before it is copied: the site
// never serves a file the engine would refuse. The folder is git-ignored;
// without it, June's card in the web app says she isn't offered here.

import 'dart:io';

import 'package:crypto/crypto.dart';

import 'june_packs.dart' show approved;

const files = ['config.json', 'tokenizer.json', 'june-pocket.safetensors'];
final out = Directory('apps/wellness/web/june/files');

Future<void> main(List<String> args) async {
  if (args.length != 1) {
    stderr.writeln('usage: dart run tool/june_web.dart <pocket_voice out dir> | --clear');
    exit(64);
  }
  if (args.single == '--clear') {
    if (out.existsSync()) out.deleteSync(recursive: true);
    print('june_web: cleared; the web app builds without her files');
    return;
  }
  final from = Directory(args.single);
  final want = approved();
  for (final f in files) {
    final file = File('${from.path}/$f');
    if (!file.existsSync()) {
      stderr.writeln('june_web: $f is missing from ${from.path}');
      exit(66);
    }
    final got = (await sha256.bind(file.openRead()).first).toString();
    if (got != want[f]) {
      stderr.writeln('june_web: $f is not the approved file (sha256 $got, approved.rs ${want[f]})');
      exit(65);
    }
  }
  out.createSync(recursive: true);
  for (final f in files) {
    File('${from.path}/$f').copySync('${out.path}/$f');
  }
  print('june_web: ${files.length} files in ${out.path}');
}
