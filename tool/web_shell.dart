// web_shell: stamps an app's web build with its offline shell (ADR-0008,
// decision 2). Run after `flutter build web --wasm`:
//
//   dart run tool/web_shell.dart wellness
//   dart run tool/web_shell.dart ops --testing
//
// `--testing` is for a build with no backend (ADR-0027, decision 5): it
// carries no core, so the core is neither required nor preloaded.
//
// It fills `build/web/sw.js` (copied from the app's web/sw.js) with:
// - VERSION: a hash of every built file, so a new build is a new cache;
// - RENDERER_VERSION: a hash of the renderer's own files (`canvaskit/`),
//   the name of the cache that keeps the variant the browser fetched on
//   first use: a build with the same renderer keeps it (the app still
//   opens offline after an update), a new renderer starts a new one;
// - PRECACHE: what a cold start needs with no network: the page, the
//   bootstrap, the compiled app, the core, the renderer the app's
//   bootstrap starts (CanvasKit or skwasm, served from the app: build with
//   --no-web-resources-cdn), the icons and the assets. Other files (the JS fallback, other renderers, symbol files)
//   are cached on first use instead.
//
// And it stamps VERSION into `build/web/index.html` (`dutiva-build`), so
// each build changes the page: a browser then fetches it whole, with the
// site's current headers. A "not modified" reply carries no
// Content-Security-Policy, so a page that never changed would keep the
// policy of whichever copy the browser first cached.

import 'dart:io';

void main(List<String> args) {
  final testing = args.contains('--testing');
  final apps = args.where((a) => a != '--testing').toList();
  if (apps.length != 1) {
    stderr.writeln('usage: dart run tool/web_shell.dart <app> [--testing]');
    exit(64);
  }
  final name = apps.single;
  final root = Directory('apps/$name/build/web');
  final sw = File('${root.path}/sw.js');
  if (!sw.existsSync()) {
    stderr.writeln('web_shell: ${sw.path} is missing; build the app for the web first');
    exit(1);
  }

  final files = <String, File>{
    for (final e in root.listSync(recursive: true))
      if (e is File) e.path.substring(root.path.length + 1).replaceAll('\\', '/'): e,
  };
  final names = files.keys.toList()..sort();

  final version = fingerprint(names.where((n) => n != 'sw.js'), files);
  final rendererVersion = fingerprint(names.where((n) => n.startsWith('canvaskit/')), files);

  // The renderer the app's bootstrap starts (web/flutter_bootstrap.js):
  // CanvasKit with the dart2js build, or skwasm with the wasm one. Only
  // that one's files are precached.
  final bootstrap = File('apps/$name/web/flutter_bootstrap.js');
  final canvasKit =
      bootstrap.existsSync() && bootstrap.readAsStringSync().contains("renderer: 'canvaskit'");
  // CanvasKit comes in two variants (Chrome's and the rest); the browser
  // loads one, which the shell keeps on first use, so neither is
  // precached (both would add about 10 MB to every install).
  final renderer = canvasKit
      ? const {'main.dart.js'}
      : const {'main.dart.mjs', 'main.dart.wasm', 'canvaskit/skwasm.js', 'canvaskit/skwasm.wasm'};
  bool boot(String n) =>
      renderer.contains(n) ||
      const {
        'index.html',
        'flutter_bootstrap.js',
        'flutter.js',
        'manifest.json',
        'favicon.png',
        'vault_store.js',
        'vault_passkey.js',
        'device_ai.js',
        'install.js',
        'passkey_lock.js',
        'push.js',
        'boot.js',
        'june/page.js',
        'pkg/dutiva_bridge.js',
        'pkg/dutiva_bridge_bg.wasm',
      }.contains(n) ||
      n.startsWith('icons/') ||
      (n.startsWith('assets/') && !n.endsWith('.symbols'));
  final precache = names.where(boot).toList();
  final app = canvasKit ? 'main.dart.js' : 'main.dart.wasm';
  for (final must in ['index.html', app, if (!testing) 'pkg/dutiva_bridge_bg.wasm']) {
    if (!precache.contains(must)) {
      stderr.writeln('web_shell: $must is missing from the build');
      exit(1);
    }
  }

  var source = sw.readAsStringSync();
  const v = "const VERSION = 'dev';";
  const r = "const RENDERER_VERSION = 'dev';";
  const p = 'const PRECACHE = [];';
  if (!source.contains(v) || !source.contains(r) || !source.contains(p)) {
    stderr.writeln('web_shell: ${sw.path} was already stamped; build again');
    exit(1);
  }
  source = source
      .replaceFirst(v, "const VERSION = '$version';")
      .replaceFirst(r, "const RENDERER_VERSION = '$rendererVersion';")
      .replaceFirst(p, 'const PRECACHE = [\n${precache.map((n) => "  '$n',").join('\n')}\n];');
  sw.writeAsStringSync(source);

  final page = File('${root.path}/index.html');
  const stamp = '<meta name="dutiva-build" content="dev">';
  var html = page.readAsStringSync();
  if (testing) {
    // No core in this build: drop its preloads, which would only 404.
    html = html.replaceAll(RegExp(r'[ \t]*<link rel="preload" href="pkg/[^"]*"[^>]*>\r?\n'), '');
  }
  if (!html.contains(stamp)) {
    stderr.writeln('web_shell: ${page.path} has no `$stamp` to fill, or was already stamped');
    exit(1);
  }
  page.writeAsStringSync(html.replaceFirst(stamp, '<meta name="dutiva-build" content="$version">'));
  final size = precache.fold<int>(0, (s, n) => s + files[n]!.lengthSync());
  stdout.writeln(
    'web_shell: $name $version, ${precache.length} files precached '
    '(${(size / 1048576).toStringAsFixed(1)} MB)',
  );
}

/// FNV-1a, 64-bit, over [names] and their files: a fingerprint, not a
/// secret. Large files count by size and edges: enough to change with any
/// build.
String fingerprint(Iterable<String> names, Map<String, File> files) {
  var hash = BigInt.parse('cbf29ce484222325', radix: 16);
  final prime = BigInt.parse('100000001b3', radix: 16);
  final mask = (BigInt.one << 64) - BigInt.one;
  void feed(List<int> bytes) {
    for (final b in bytes) {
      hash = ((hash ^ BigInt.from(b)) * prime) & mask;
    }
  }

  for (final name in names) {
    feed(name.codeUnits);
    final bytes = files[name]!.readAsBytesSync();
    feed(
      bytes.length > 1 << 20 ? [...bytes.take(4096), ...bytes.skip(bytes.length - 4096)] : bytes,
    );
    feed(bytes.length.toString().codeUnits);
  }
  return hash.toRadixString(16).padLeft(16, '0');
}
