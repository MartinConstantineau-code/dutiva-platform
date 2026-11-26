// build: writes the site into public/, which Vercel serves as it is.
//
//   dart run tool/build.dart          rebuilds public/ (stale files removed)
//   dart run tool/build.dart --check  fails if public/ is not what the
//                                     sources build (run before committing)
//   dart run tool/build.dart --preview [dir]
//                                     writes the site to dir (default
//                                     build/preview, never committed) with
//                                     every app's prices and the bundles
//                                     shown, to review before switching any
//                                     on in lib/pricing.dart (ADR-0033)
//
// public/ is generated and committed, so the host needs no build step and
// no Dart. Never edit it by hand.

import 'dart:io';

import 'package:dutiva_website/build.dart';
import 'package:dutiva_website/pricing.dart';

void main(List<String> args) {
  final at = args.indexOf('--preview');
  if (at >= 0) {
    final out = at + 1 < args.length ? args[at + 1] : 'build/preview';
    showAllPrices = true;
    final site = buildSite();
    for (final e in site.entries) {
      File('$out/${e.key}')
        ..createSync(recursive: true)
        ..writeAsBytesSync(e.value);
    }
    stdout.writeln('build: wrote the preview, every price shown, to $out/ (not public/)');
    return;
  }
  final check = args.contains('--check');
  final site = buildSite();
  final dir = Directory('public');

  final existing = dir.existsSync()
      ? dir
            .listSync(recursive: true)
            .whereType<File>()
            .map((f) => f.path.substring(dir.path.length + 1).replaceAll('\\', '/'))
            .toSet()
      : <String>{};

  final stale = existing.difference(site.keys.toSet());
  final changed = site.entries
      .where((e) {
        final f = File('public/${e.key}');
        return !f.existsSync() || !_same(f.readAsBytesSync(), e.value);
      })
      .map((e) => e.key);

  if (check) {
    if (stale.isEmpty && changed.isEmpty) {
      stdout.writeln('build: public/ is up to date (${site.length} files)');
      return;
    }
    for (final s in stale) {
      stderr.writeln('build: stale public/$s');
    }
    for (final c in changed) {
      stderr.writeln('build: out of date public/$c');
    }
    stderr.writeln('build: run dart run tool/build.dart');
    exit(1);
  }

  for (final s in stale) {
    File('public/$s').deleteSync();
  }
  for (final e in site.entries) {
    File('public/${e.key}')
      ..createSync(recursive: true)
      ..writeAsBytesSync(e.value);
  }
  for (final d in dir.listSync(recursive: true).whereType<Directory>().toList().reversed) {
    if (d.listSync().isEmpty) d.deleteSync();
  }
  final bytes = site.values.fold<int>(0, (n, b) => n + b.length);
  stdout.writeln('build: wrote ${site.length} files (${(bytes / 1024).round()} KB) to public/');
}

bool _same(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
