// check_voice_builds: nothing of June's engine can reach a release build.
//
//   dart run tool/check_voice_builds.dart   (from the repository root)
//
// June ships in Wellness debug builds only (ADR-0004): `local-voice`
// pulls in the Pocket TTS runtime and `voice-tuning` its tuner. This
// check fails when:
// 1. either feature appears in a non-debug `dutivaBridgeCargoFlags.*`
//    Gradle property (release and profile builds), or anywhere in the
//    Wear or Invest Android build files — those builds never carry the
//    engine;
// 2. a workspace Cargo.toml's `[features] default = [...]` turns either
//    one on;
// 3. `.cargo/config.toml` grows an Android target section — cargo-ndk
//    reads it, so a `[target.*-linux-android]` table would compile the
//    pinned instructions into every Android build, Wear included.
//
// The symbol-level proof that a release libdutiva_bridge.so carries no
// ptts/xn code lives in `packages/dutiva_bridge/rust/tests/` as the
// ignored `release_lib_has_no_voice_symbols` test (run it by hand:
// `cargo test -p dutiva_bridge --release -- --ignored`).

import 'dart:io';

final failures = <String>[];
void fail(String where, String why) => failures.add('$where: $why');

const voiceFeatures = ['local-voice', 'voice-tuning'];

/// Folders never entered: build trees' paths can be too long to list on
/// Windows, and generated/vendored trees hold no build settings.
final skipDir = RegExp(r'(^|[\\/])(build|\.git|\.dart_tool|\.gradle|target|node_modules|cargokit)([\\/]|$)');

String rel(String path) => path.replaceAll('\\', '/');

/// Every file under [root] matching [name], skipping generated trees.
Iterable<File> filesUnder(Directory root, RegExp name) sync* {
  if (!root.existsSync()) return;
  for (final e in root.listSync(followLinks: false)) {
    if (skipDir.hasMatch(e.path)) continue;
    if (e is Directory) {
      yield* filesUnder(e, name);
    } else if (e is File && name.hasMatch(rel(e.path))) {
      yield e;
    }
  }
}

/// The Gradle/build files that decide what an app compiles: every
/// properties and Gradle file under apps/ and the bridge plugin. Cargokit
/// turns `dutivaBridgeCargoFlags.<buildMode>` into `cargo build` flags.
void checkGradleFiles() {
  final roots = [Directory('apps'), Directory('packages/dutiva_bridge')];
  final name = RegExp(r'\.(properties|gradle|gradle\.kts)$');
  final flagProp = RegExp(r'^\s*dutivaBridgeCargoFlags(?:\.([A-Za-z]+))?\s*=');
  for (final root in roots) {
    for (final e in filesUnder(root, name)) {
      final path = rel(e.path);
      var lineNo = 0;
      for (final raw in e.readAsLinesSync()) {
        lineNo++;
        // A line comment can say "never enable local-voice"; what fails
        // is the feature name in a setting, not in prose.
        final line = raw.replaceAll(RegExp('//.*'), '').replaceAll(RegExp('#.*'), '');
        final m = flagProp.firstMatch(line);
        if (m != null) {
          final mode = m.group(1) ?? '';
          for (final f in voiceFeatures) {
            if (line.contains(f) && mode != 'debug') {
              fail('$path:$lineNo', '`$f` in `dutivaBridgeCargoFlags${mode.isEmpty ? '' : '.$mode'}` — the engine may only ride a debug build');
            }
          }
        }
        final isWearOrInvest = path.startsWith('apps/invest-wear/') || path.startsWith('apps/invest/');
        if (isWearOrInvest) {
          for (final f in voiceFeatures) {
            if (line.contains(f)) {
              fail('$path:$lineNo', '`$f` named in a Wear/Invest build file — those apps never carry the engine');
            }
          }
        }
      }
    }
  }
}

/// No workspace crate may default `local-voice` or `voice-tuning` on.
void checkCargoDefaults() {
  for (final e in filesUnder(Directory('.'), RegExp(r'Cargo\.toml$'))) {
    final path = rel(e.path);
    if (path.startsWith('./.cargo/') || path.startsWith('.cargo/')) continue;
    var inFeatures = false;
    var lineNo = 0;
    for (final raw in e.readAsLinesSync()) {
      lineNo++;
      final line = raw.replaceAll(RegExp('#.*'), '').trim();
      if (line.startsWith('[')) inFeatures = line == '[features]';
      if (!inFeatures || !line.startsWith('default')) continue;
      for (final f in voiceFeatures) {
        if (line.contains('"$f"') || line.contains("'$f'")) {
          fail('$path:$lineNo', '`$f` in `[features] default` — a default build must never compile the engine');
        }
      }
    }
  }
}

/// The repo's .cargo/config.toml must stay free of Android target
/// sections: cargo-ndk reads it, and a target table's rustflags reach
/// every ABI of every app — including the Wear release.
void checkCargoConfig() {
  final f = File('.cargo/config.toml');
  if (!f.existsSync()) return;
  var lineNo = 0;
  for (final raw in f.readAsLinesSync()) {
    lineNo++;
    final line = raw.replaceAll(RegExp('#.*'), '').trim();
    if (line.startsWith('[target.') && line.contains('android')) {
      fail('.cargo/config.toml:$lineNo', 'an Android target section — cargo-ndk applies it to every app; pins belong to cargokit\'s local-voice env only');
    }
    if (line.startsWith('[') && line.contains('cfg(') && line.contains('android')) {
      fail('.cargo/config.toml:$lineNo', 'a cfg() target section naming android');
    }
  }
}

void main() {
  checkGradleFiles();
  checkCargoDefaults();
  checkCargoConfig();
  if (failures.isNotEmpty) {
    stderr.writeln('check_voice_builds: ${failures.length} failure(s)');
    for (final f in failures) {
      stderr.writeln('  $f');
    }
    exit(1);
  }
  print('check_voice_builds: clean');
}
