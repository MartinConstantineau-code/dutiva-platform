// june_packs: puts June's files in the Wellness app's two Play asset packs
// (ADR-0004: her model and her voice, delivered on demand by Google Play).
//
//   dart run tool/june_packs.dart <a tool/pocket_voice --out dir>
//   dart run tool/june_packs.dart --clear
//
// Every file is checked by SHA-256 against the recipe the engine compiles
// in (core/dutiva-speech/src/approved.rs) before it is copied: a pack
// never carries a file the engine would refuse. The pack folders are
// git-ignored; with them filled, `flutter build appbundle` includes the
// packs (apps/wellness/android/settings.gradle.kts), and without them the
// app builds as before.

import 'dart:io';

import 'package:crypto/crypto.dart';

const packs = {
  'june_model': ['config.json', 'model.safetensors', 'tokenizer.json'],
  'june_voice': ['june-pocket.safetensors'],
};

/// approved.rs's field for each file.
const fields = {
  'config.json': 'config_sha256',
  'model.safetensors': 'weights_sha256',
  'tokenizer.json': 'tokenizer_sha256',
  'june-pocket.safetensors': 'voice_sha256',
};

Directory packDir(String pack) => Directory('apps/wellness/android/$pack/src/main/assets');

/// June's approved hashes, read from the engine's own source.
Map<String, String> approved() {
  final src = File('core/dutiva-speech/src/approved.rs').readAsStringSync();
  final start = src.indexOf('JUNE_POCKET_1');
  if (start < 0) throw StateError('approved.rs has no JUNE_POCKET_1');
  final out = <String, String>{};
  for (final MapEntry(key: file, value: field) in fields.entries) {
    final m = RegExp('$field:\\s*"([0-9a-f]{64})"').firstMatch(src.substring(start));
    if (m == null) throw StateError('approved.rs has no $field for June');
    out[file] = m.group(1)!;
  }
  return out;
}

Future<void> main(List<String> args) async {
  if (args.length != 1) {
    stderr.writeln('usage: dart run tool/june_packs.dart <pocket_voice out dir> | --clear');
    exit(64);
  }
  if (args.single == '--clear') {
    for (final pack in packs.keys) {
      final d = packDir(pack);
      if (d.existsSync()) d.deleteSync(recursive: true);
      d.createSync(recursive: true);
    }
    print('june_packs: cleared; the app builds without her packs');
    return;
  }
  final from = Directory(args.single);
  final want = approved();
  for (final MapEntry(key: pack, value: files) in packs.entries) {
    for (final f in files) {
      final file = File('${from.path}/$f');
      if (!file.existsSync()) {
        stderr.writeln('june_packs: $f is missing from ${from.path}');
        exit(66);
      }
      final got = (await sha256.bind(file.openRead()).first).toString();
      if (got != want[f]) {
        stderr.writeln(
          'june_packs: $f is not the approved file (sha256 $got, approved.rs ${want[f]})',
        );
        exit(65);
      }
    }
    final d = packDir(pack)..createSync(recursive: true);
    for (final f in files) {
      File('${from.path}/$f').copySync('${d.path}/$f');
    }
    final size = files.fold<int>(0, (s, f) => s + File('${d.path}/$f').lengthSync());
    print('june_packs: $pack ${(size / 1e6).toStringAsFixed(1)} MB');
  }
}
