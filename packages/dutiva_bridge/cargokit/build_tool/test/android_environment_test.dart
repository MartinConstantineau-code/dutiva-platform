import 'dart:io';

import 'package:build_tool/src/android_environment.dart';
import 'package:build_tool/src/target.dart';
import 'package:test/test.dart';

String? _sdkPath() {
  final sdk = Platform.environment['ANDROID_SDK_ROOT'] ??
      Platform.environment['ANDROID_HOME'];
  if (sdk == null || !Directory('$sdk/ndk').existsSync()) return null;
  return sdk;
}

String _ndkVersion(String sdkPath) {
  final versions = Directory('$sdkPath/ndk')
      .listSync()
      .whereType<Directory>()
      .map((d) => d.uri.pathSegments.where((s) => s.isNotEmpty).last)
      .toList()
    ..sort();
  return versions.last;
}

Map<String, String> envFor(
  Target target,
  String tempDir, {
  required bool localVoice,
  required bool debug,
}) async {
  final sdk = _sdkPath()!;
  final env = AndroidEnvironment(
    sdkPath: sdk,
    ndkVersion: _ndkVersion(sdk),
    minSdkVersion: 21,
    targetTempDir: tempDir,
    target: target,
  );
  return env.buildEnvironment(localVoice: localVoice, debug: debug);
}

String rustFlags(Map<String, String> env, String rust) =>
    env['CARGO_TARGET_${rust.replaceAll('-', '_').toUpperCase()}_RUSTFLAGS']!;

void main() {
  final arm64 =
      Target.all.firstWhere((t) => t.rust == 'aarch64-linux-android');
  final x64 = Target.all.firstWhere((t) => t.rust == 'x86_64-linux-android');
  final armv7 =
      Target.all.firstWhere((t) => t.rust == 'armv7-linux-androideabi');

  late String tempDir;
  setUpAll(() {
    if (_sdkPath() == null) {
      fail('ANDROID_SDK_ROOT must point at an SDK with an NDK installed');
    }
    tempDir = Directory.systemTemp
        .createTempSync('cargokit_env_test')
        .absolute
        .path;
  });

  test('release without local-voice (Wear, Invest) pins no CPU features',
      () async {
    for (final target in [arm64, x64, armv7]) {
      final flags = rustFlags(
        await envFor(target, tempDir, localVoice: false, debug: false),
        target.rust,
      );
      expect(flags, isNot(contains('target-feature')),
          reason: '${target.rust} must not see dotprod/fp16');
      expect(flags, isNot(contains('target-cpu')),
          reason: '${target.rust} keeps the plain baseline');
    }
  });

  test('local-voice carries xn pins on both 64-bit ABIs', () async {
    final flags = rustFlags(
      await envFor(arm64, tempDir, localVoice: true, debug: true),
      arm64.rust,
    );
    expect(flags, contains('+dotprod,+fp16'));
    expect(flags, contains('target-cpu=generic'));
    final x64Flags = rustFlags(
      await envFor(x64, tempDir, localVoice: true, debug: true),
      x64.rust,
    );
    expect(x64Flags, contains('target-cpu=x86-64-v2'));
    // 32-bit targets get no pins either way.
    final v7Flags = rustFlags(
      await envFor(armv7, tempDir, localVoice: true, debug: true),
      armv7.rust,
    );
    expect(v7Flags, isNot(contains('target-feature')));
    expect(v7Flags, isNot(contains('target-cpu')));
  });

  test('page size and hash style stay on every 64-bit target', () async {
    for (final target in [arm64, x64]) {
      for (final localVoice in [true, false]) {
        final flags = rustFlags(
          await envFor(target, tempDir,
              localVoice: localVoice, debug: false),
          target.rust,
        );
        expect(flags, contains('max-page-size=16384'));
        expect(flags, contains('--hash-style=both'));
      }
    }
  });

  test('strip=symbols is release-only', () async {
    final release = rustFlags(
      await envFor(arm64, tempDir, localVoice: true, debug: false),
      arm64.rust,
    );
    expect(release, contains('strip=symbols'));
    final debug = rustFlags(
      await envFor(arm64, tempDir, localVoice: true, debug: true),
      arm64.rust,
    );
    expect(debug, isNot(contains('strip=symbols')));
  });
}
