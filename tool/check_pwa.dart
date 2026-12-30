// check_pwa: each app's web build stays an installable, offline progressive
// web app (ADR-0008, decision 2), from the source in its `web/`:
//
// - the manifest: its name, standalone display, scope and start, the
//   page's background from the design tokens, the icons a browser asks for
//   (192 and 512, plain and maskable, each a file there), and the share
//   target that receives a carried memory (ADR-0002), and none in HR,
//   which never receives one;
// - the manifest's launch handling: a link opened while the installed
//   app is open goes to its window (`navigate-existing`);
// - the page: the manifest linked, the browser's bar in each theme's
//   background, no pull-to-refresh or bounce at its edges
//   (`overscroll-behavior: none`), the base href left for `flutter build
//   web`, the vault's store, the install offer, the passkey lock and the
//   boot scripts, and nothing loaded from another origin; the scripts every app shares
//   (the vault's store, the lock, the install offer, `boot.js`) the same
//   bytes as HR's;
// - the offline shell: `boot.js` registers `sw.js` and nudges the web
//   engine to measure the restored viewport when a mobile browser brings
//   the page back, when the keyboard's focus changes, and through a
//   same-document navigation; `sw.js` is still the
//   unstamped source (`tool/web_shell.dart` stamps a build, never this),
//   keeps the app's own files, takes a share in a POST, and never touches
//   another origin;
// - a model on this device: `web/device_ai.js`, where an app has it, is
//   the dutiva_device_ai package's own (ADR-0018), and opens the shared
//   store's clean `/frame` address in deployment while keeping the file
//   address for a laptop's static test server;
// - the images: each manifest icon and `favicon.png` is a real PNG (the
//   8-byte signature, then an IHDR), each icon at the size the manifest
//   states; and every PNG staged in git, in any app or package, starts
//   with the signature. A PNG copied through a text path (CRLF turned to
//   LF) is stored as it is, since `.gitattributes`' `binary` only stops
//   git's own conversion: this is what caught Sentinel's icons.
//
//   dart run tool/check_pwa.dart        # from the repo root; in the pre-commit gate

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// A PNG's first eight bytes; a file that starts otherwise is not one.
const _pngSignature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

bool _isPng(List<int> b) {
  if (b.length < 24) return false;
  for (var i = 0; i < 8; i++) {
    if (b[i] != _pngSignature[i]) return false;
  }
  return String.fromCharCodes(b.sublist(12, 16)) == 'IHDR';
}

/// A PNG's width and height, from its IHDR.
(int, int) _pngSize(List<int> b) {
  final d = ByteData.sublistView(Uint8List.fromList(b.sublist(16, 24)));
  return (d.getUint32(0), d.getUint32(4));
}

/// The PNGs staged in git whose bytes do not start with the signature.
Future<List<String>> _brokenStagedPngs() async {
  final listed = Process.runSync('git', ['ls-files', '-s', '-z', '--', '*.png']);
  if (listed.exitCode != 0) return ['git ls-files failed: ${listed.stderr}'];
  final entries = (listed.stdout as String)
      .split('\x00')
      .where((e) => e.isNotEmpty)
      .map((e) => (sha: e.split(' ')[1], path: e.split('\t').last))
      .toList();
  if (entries.isEmpty) return const [];
  // One `git cat-file --batch` for every blob: `<sha> blob <size>\n`,
  // the bytes, then `\n`, in the order asked.
  final git = await Process.start('git', ['cat-file', '--batch']);
  // Read while writing: git answers as it goes, and a full pipe would
  // otherwise wait on us forever.
  final out = BytesBuilder(copy: false);
  final reading = git.stdout.forEach(out.add);
  git.stdin.write(entries.map((e) => '${e.sha}\n').join());
  await git.stdin.close();
  await reading;
  await git.exitCode;
  final bytes = out.takeBytes();
  final broken = <String>[];
  var at = 0;
  for (final e in entries) {
    final eol = bytes.indexOf(0x0A, at);
    final header = eol < 0 ? '' : String.fromCharCodes(bytes.sublist(at, eol));
    final size = int.tryParse(header.split(' ').last);
    if (size == null || !header.contains(' blob ')) {
      broken.add(e.path);
      break;
    }
    if (!_isPng(bytes.sublist(eol + 1, eol + 1 + size))) broken.add(e.path);
    at = eol + 1 + size + 1;
  }
  return broken;
}

/// Each web app and the token its page is painted with.
const _apps = {
  'wellness': 'floor',
  'invest': 'floor',
  'hr': 'floor',
  'press': 'floor',
  'ops': 'floor',
  'sentinel': 'floor',
  'careers': 'floor',
  'library': 'floor',
  'economie': 'floor',
};

/// Apps painted with another file's colours (Press, Ops and Sentinel wear the
/// shared base, ADR-0022, ADR-0023 and ADR-0024).
const _tokens = {
  'press': 'dutiva',
  'ops': 'dutiva',
  'sentinel': 'dutiva',
  'careers': 'dutiva',
  'library': 'dutiva',
};

/// Apps that take no carried memory (ADR-0002: Dutiva HR is never a
/// destination; Press, Ops and Sentinel keep no memory to carry, ADR-0022,
/// ADR-0023 and ADR-0024; Library keeps files, not memories, ADR-0028).
const _noCarry = {'hr', 'press', 'ops', 'sentinel', 'careers', 'library', 'economie'};

/// A product's colours: its own file over the shared base when it names
/// one (ADR-0017), its own file alone otherwise.
Map<String, dynamic> _colors(String app) {
  final own = jsonDecode(_read('packages/dutiva_design/tokens/$app.json')) as Map<String, dynamic>;
  final base = own['base'] == 'dutiva'
      ? jsonDecode(_read('packages/dutiva_design/tokens/dutiva.json')) as Map<String, dynamic>
      : const <String, dynamic>{};
  Map<String, dynamic> theme(String t) => {
    ...?((base['color'] as Map?)?[t] as Map<String, dynamic>?),
    ...?((own['color'] as Map?)?[t] as Map<String, dynamic>?),
  };
  return {'light': theme('light'), 'dark': theme('dark')};
}

/// The web scripts that are the same file in every app, and the app whose
/// copy the others must match. `flutter_bootstrap.js` is not one: Wellness's
/// keeps its own note on the renderer.
const _shared = ['vault_store.js', 'passkey_lock.js', 'install.js', 'boot.js'];
const _sharedFrom = 'hr';

bool _sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

final _problems = <String>[];

void _must(bool ok, String app, String what) {
  if (!ok) _problems.add('$app: $what');
}

String _read(String path) => File(path).readAsStringSync();

Future<void> main() async {
  final sharedDeviceAi = _read('packages/dutiva_device_ai/web/device_ai.js');
  _must(
    sharedDeviceAi.contains('modelsFramePath()') &&
        sharedDeviceAi.contains("return '/frame';") &&
        sharedDeviceAi.contains("return '/frame.html';") &&
        sharedDeviceAi.contains('modelsOrigin() + modelsFramePath()'),
    'dutiva_device_ai',
    'the shared model frame does not distinguish the deployed clean address from a local file',
  );
  for (final MapEntry(key: app, value: token) in _apps.entries) {
    final web = 'apps/$app/web';
    if (!Directory(web).existsSync()) {
      _problems.add('$app: no $web (ADR-0008: every app is also a web app)');
      continue;
    }
    final colors = _colors(_tokens[app] ?? app);
    final light = ((colors['light'] as Map)[token] as String).toUpperCase();
    final dark = ((colors['dark'] as Map)[token] as String).toUpperCase();

    // The manifest.
    final m = jsonDecode(_read('$web/manifest.json')) as Map<String, dynamic>;
    _must(
      (m['name'] as String? ?? '').startsWith('Dutiva '),
      app,
      'manifest name is not "Dutiva …"',
    );
    _must((m['short_name'] as String? ?? '').isNotEmpty, app, 'manifest has no short_name');
    _must(m['display'] == 'standalone', app, 'manifest display is not standalone');
    _must(
      m['start_url'] == './' && m['scope'] == './',
      app,
      'manifest start_url and scope are not ./',
    );
    _must(m['id'] != null, app, 'manifest has no id');
    _must(m['prefer_related_applications'] == false, app, 'manifest prefers a store app');
    // Opened from a link while it's already open, the installed app's
    // window goes there, as an app does, rather than opening a second one.
    final launch = m['launch_handler'] as Map<String, dynamic>?;
    _must(
      (launch?['client_mode'] as List?)?.first == 'navigate-existing',
      app,
      'manifest has no launch_handler navigating the open window',
    );
    _must(
      (m['background_color'] as String?)?.toUpperCase() == light &&
          (m['theme_color'] as String?)?.toUpperCase() == light,
      app,
      'manifest colours are not the light theme\'s $token ($light)',
    );
    final icons = (m['icons'] as List? ?? []).cast<Map<String, dynamic>>();
    for (final size in ['192x192', '512x512']) {
      for (final maskable in [false, true]) {
        final icon = icons.where(
          (i) => i['sizes'] == size && (i['purpose'] == 'maskable') == maskable,
        );
        _must(icon.isNotEmpty, app, 'manifest has no ${maskable ? 'maskable ' : ''}$size icon');
        for (final i in icon) {
          _must(File('$web/${i['src']}').existsSync(), app, '${i['src']} is missing');
        }
      }
    }
    final share = m['share_target'] as Map<String, dynamic>?;
    if (_noCarry.contains(app)) {
      _must(
        share == null,
        app,
        'manifest has a share target (this app never receives one, ADR-0002)',
      );
    } else {
      _must(
        share != null && share['method'] == 'POST' && '${share['action']}'.contains('share-target'),
        app,
        'manifest has no POST share target (a carried memory, ADR-0002)',
      );
    }
    _must(File('$web/favicon.png').existsSync(), app, 'favicon.png is missing');

    // The images: real PNGs, each icon at its stated size.
    for (final i in icons) {
      final f = File('$web/${i['src']}');
      if (!f.existsSync()) continue;
      final b = f.readAsBytesSync();
      if (!_isPng(b)) {
        _problems.add('$app: ${i['src']} is not a PNG (no PNG signature and IHDR)');
        continue;
      }
      final (w, h) = _pngSize(b);
      _must(
        '${w}x$h' == i['sizes'],
        app,
        '${i['src']} is ${w}x$h, the manifest says ${i['sizes']}',
      );
    }
    final favicon = File('$web/favicon.png');
    if (favicon.existsSync()) {
      _must(_isPng(favicon.readAsBytesSync()), app, 'favicon.png is not a PNG (no PNG signature)');
    }

    // The page.
    final page = _read('$web/index.html');
    _must(
      page.contains('<link rel="manifest" href="manifest.json">'),
      app,
      'index.html links no manifest',
    );
    _must(
      page.contains(r'<base href="$FLUTTER_BASE_HREF">'),
      app,
      'index.html has no base href to fill',
    );
    _must(page.contains('<meta name="dutiva-build" content="dev">'), app, 'index.html was stamped');
    _must(
      page.contains('overscroll-behavior: none'),
      app,
      'index.html lets the page pull to refresh or bounce',
    );
    _must(
      RegExp(
        'theme-color" content="$light" media="\\(prefers-color-scheme: light\\)"',
        caseSensitive: false,
      ).hasMatch(page),
      app,
      'index.html light theme-color is not $light',
    );
    _must(
      RegExp(
        'theme-color" content="$dark" media="\\(prefers-color-scheme: dark\\)"',
        caseSensitive: false,
      ).hasMatch(page),
      app,
      'index.html dark theme-color is not $dark',
    );
    for (final script in [
      'vault_store.js',
      if (app == 'invest') 'vault_passkey.js',
      'passkey_lock.js',
      'install.js',
      'boot.js',
      'flutter_bootstrap.js',
    ]) {
      _must(page.contains('src="$script"'), app, 'index.html loads no $script');
      _must(File('$web/$script').existsSync(), app, '$script is missing');
    }
    // The scripts every app carries the same: one copy, kept in step. A
    // change lands in HR's and is copied to the others in the same commit.
    for (final script in _shared) {
      final own = File('$web/$script');
      final ref = File('apps/$_sharedFrom/web/$script');
      if (app == _sharedFrom || !own.existsSync() || !ref.existsSync()) continue;
      _must(
        _sameBytes(own.readAsBytesSync(), ref.readAsBytesSync()),
        app,
        '$script differs from apps/$_sharedFrom/web/$script (copy it over)',
      );
    }
    _must(
      !RegExp(r'''(src|href)="(https?:)?//''').hasMatch(page),
      app,
      'index.html loads something from another origin',
    );

    // The offline shell.
    _must(_read('$web/boot.js').contains("register('sw.js')"), app, 'boot.js registers no sw.js');
    _must(
      _read('$web/boot.js').contains("visualViewport.dispatchEvent(new Event('resize'))"),
      app,
      'boot.js does not make the web engine measure the restored mobile viewport',
    );
    _must(
      _read('$web/boot.js')
          .contains("document.addEventListener('focusout', measureViewportSoon, true)"),
      app,
      'boot.js does not measure the mobile viewport when the keyboard closes',
    );
    _must(
      _read('$web/boot.js').contains("history[method] = function ()"),
      app,
      'boot.js does not measure the mobile viewport through a same-document navigation',
    );
    // The page is `/app`, outside the worker's folder: the worker must take
    // the page as its scope, or nothing opens offline (2026-11-28).
    _must(
      _read('$web/boot.js').contains("register('sw.js', { scope: scope })"),
      app,
      'boot.js registers sw.js at its folder only: the page at /app would be outside its scope',
    );
    _must(
      _read('$web/sw.js').contains('const BASE = self.registration.scope'),
      app,
      'sw.js resolves its files against the scope: with the page as its scope they land outside /app/',
    );
    final sw = _read('$web/sw.js');
    _must(
      sw.contains("const VERSION = 'dev';"),
      app,
      'sw.js was stamped (tool/web_shell.dart stamps a build)',
    );
    _must(sw.contains("const CACHE = 'dutiva-$app-'"), app, 'sw.js cache is not named for $app');
    _must(
      sw.contains('__dutiva_cache_complete') &&
          sw.contains('__dutiva_client_build/') &&
          sw.contains('pageBuild'),
      app,
      'sw.js does not gate caches on a complete stamped build',
    );
    _must(
      !sw.contains('APP_WAIT') &&
          !sw.contains('Promise.race') &&
          !sw.contains('clients.claim') &&
          sw.contains("{ cache: 'no-store' }"),
      app,
      'sw.js can still mix builds through a timed or HTTP-cached fallback',
    );
    _must(sw.contains("addEventListener('fetch'"), app, 'sw.js serves nothing offline');
    _must(sw.contains("searchParams.has('share-target')"), app, 'sw.js takes no share');
    if (_noCarry.contains(app)) {
      _must(!sw.contains('formData'), app, 'sw.js reads a share (this app never receives one)');
    }
    _must(
      sw.contains('url.origin !== self.location.origin) return;'),
      app,
      'sw.js may touch another origin',
    );
    // A model on this device (ADR-0018): an app that carries the page's
    // side carries the package's own, unchanged.
    final deviceAi = File('$web/device_ai.js');
    if (deviceAi.existsSync()) {
      _must(
        deviceAi.readAsStringSync() == _read('packages/dutiva_device_ai/web/device_ai.js'),
        app,
        'web/device_ai.js differs from packages/dutiva_device_ai/web/device_ai.js (copy it)',
      );
    }
  }
  for (final path in await _brokenStagedPngs()) {
    _problems.add('git: $path is staged without the PNG signature (copied as text?)');
  }
  if (_problems.isNotEmpty) {
    stderr.writeln('check_pwa: ${_problems.length} problem(s)');
    for (final p in _problems) {
      stderr.writeln('  $p');
    }
    exit(1);
  }
  stdout.writeln(
    'check_pwa: ${_apps.keys.join(', ')} are installable, offline web apps; every staged PNG is a PNG',
  );
}
