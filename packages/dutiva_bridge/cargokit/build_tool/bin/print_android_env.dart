/// Dry-run: prints the Android rustflags cargokit would set for each
/// (ABI, build mode, local-voice) combination, so the CPU-pin scope can be
/// checked without a full Gradle build. Run from the build_tool package:
///
///   dart run bin/print_android_env.dart
library;

import 'dart:io';

import 'package:build_tool/src/android_environment.dart';
import 'package:build_tool/src/target.dart';

Future<void> main() async {
  final sdkPath = Platform.environment['ANDROID_SDK_ROOT'] ??
      Platform.environment['ANDROID_HOME'] ??
      '';
  final ndkDir = Directory('$sdkPath/ndk');
  if (!ndkDir.existsSync()) {
    stderr.writeln('No NDK under $sdkPath — set ANDROID_SDK_ROOT.');
    exit(1);
  }
  final ndkVersion = ndkDir
      .listSync()
      .whereType<Directory>()
      .map((d) => d.uri.pathSegments.where((s) => s.isNotEmpty).last)
      .toList()
    ..sort();
  final latestNdk = ndkVersion.last;
  final tempDir = Directory.systemTemp
      .createTempSync('cargokit_env_dry_run')
      .absolute
      .path;
  for (final rust in [
    'armv7-linux-androideabi',
    'aarch64-linux-android',
    'x86_64-linux-android',
  ]) {
    final target = Target.all.firstWhere((t) => t.rust == rust);
    for (final localVoice in [false, true]) {
      for (final debug in [false, true]) {
        final env = await AndroidEnvironment(
          sdkPath: sdkPath,
          ndkVersion: latestNdk,
          minSdkVersion: 21,
          targetTempDir: tempDir,
          target: target,
        ).buildEnvironment(localVoice: localVoice, debug: debug);
        final key =
            'CARGO_TARGET_${rust.replaceAll('-', '_').toUpperCase()}_RUSTFLAGS';
        stdout.writeln('$rust'
            '${localVoice ? ' +local-voice' : ''}'
            '${debug ? ' debug' : ' release'}:'
            '\n  ${env[key]}');
      }
    }
  }
}
