/// This is copied from Cargokit (which is the official way to use it currently)
/// Details: https://fzyzcjy.github.io/flutter_rust_bridge/manual/integrate/builtin

import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:path/path.dart' as path;
import 'package:version/version.dart';

import 'target.dart';
import 'util.dart';

class AndroidEnvironment {
  AndroidEnvironment({
    required this.sdkPath,
    required this.ndkVersion,
    required this.minSdkVersion,
    required this.targetTempDir,
    required this.target,
  });

  static void clangLinkerWrapper(List<String> args) {
    final clang = Platform.environment['_CARGOKIT_NDK_LINK_CLANG'];
    if (clang == null) {
      throw Exception(
          "cargo-ndk rustc linker: didn't find _CARGOKIT_NDK_LINK_CLANG env var");
    }
    final target = Platform.environment['_CARGOKIT_NDK_LINK_TARGET'];
    if (target == null) {
      throw Exception(
          "cargo-ndk rustc linker: didn't find _CARGOKIT_NDK_LINK_TARGET env var");
    }

    runCommand(clang, [
      target,
      ...args,
    ]);
  }

  /// Full path to Android SDK.
  final String sdkPath;

  /// Full version of Android NDK.
  final String ndkVersion;

  /// Minimum supported SDK version.
  final int minSdkVersion;

  /// Target directory for build artifacts.
  final String targetTempDir;

  /// Target being built.
  final Target target;

  bool ndkIsInstalled() {
    final ndkPath = path.join(sdkPath, 'ndk', ndkVersion);
    final ndkPackageXml = File(path.join(ndkPath, 'package.xml'));
    return ndkPackageXml.existsSync();
  }

  void installNdk({
    required String javaHome,
  }) {
    final sdkManagerExtension = Platform.isWindows ? '.bat' : '';
    final sdkManager = path.join(
      sdkPath,
      'cmdline-tools',
      'latest',
      'bin',
      'sdkmanager$sdkManagerExtension',
    );

    log.info('Installing NDK $ndkVersion');
    runCommand(sdkManager, [
      '--install',
      'ndk;$ndkVersion',
    ], environment: {
      'JAVA_HOME': javaHome,
    });
  }

  /// [localVoice]: the cargo invocation carries `--features local-voice`
  /// (Wellness debug today) — only then do xn's CPU/feature pins apply.
  /// [debug]: debug builds keep symbols for readable native crashes.
  Future<Map<String, String>> buildEnvironment({
    required bool localVoice,
    required bool debug,
  }) async {
    final hostArch = Platform.isMacOS
        ? "darwin-x86_64"
        : (Platform.isLinux ? "linux-x86_64" : "windows-x86_64");

    final ndkPath = path.join(sdkPath, 'ndk', ndkVersion);
    final toolchainPath = path.join(
      ndkPath,
      'toolchains',
      'llvm',
      'prebuilt',
      hostArch,
      'bin',
    );

    final minSdkVersion =
        math.max(target.androidMinSdkVersion!, this.minSdkVersion);

    final exe = Platform.isWindows ? '.exe' : '';

    final arKey = 'AR_${target.rust}';
    final arValue = ['${target.rust}-ar', 'llvm-ar', 'llvm-ar.exe']
        .map((e) => path.join(toolchainPath, e))
        .firstWhereOrNull((element) => File(element).existsSync());
    if (arValue == null) {
      throw Exception('Failed to find ar for $target in $toolchainPath');
    }

    final targetArg = '--target=${target.rust}$minSdkVersion';

    final ccKey = 'CC_${target.rust}';
    final ccValue = path.join(toolchainPath, 'clang$exe');
    final cfFlagsKey = 'CFLAGS_${target.rust}';
    final cFlagsValue = targetArg;

    final cxxKey = 'CXX_${target.rust}';
    final cxxValue = path.join(toolchainPath, 'clang++$exe');
    final cxxFlagsKey = 'CXXFLAGS_${target.rust}';
    final cxxFlagsValue = targetArg;

    final linkerKey =
        'cargo_target_${target.rust.replaceAll('-', '_')}_linker'.toUpperCase();

    final ranlibKey = 'RANLIB_${target.rust}';
    final ranlibValue = path.join(toolchainPath, 'llvm-ranlib$exe');

    final ndkVersionParsed = Version.parse(ndkVersion);
    // Per-target RUSTFLAGS: CARGO_ENCODED_RUSTFLAGS would override the
    // repo's .cargo/config.toml for every target at once, while the
    // target-scoped env var carries this target's own pins (and still
    // wins over the config file).
    final rustFlagsKey =
        'CARGO_TARGET_${target.rust.replaceAll('-', '_').toUpperCase()}_RUSTFLAGS';
    final rustFlagsValue = _androidRustFlags(
      targetTempDir,
      ndkVersionParsed,
      target,
      localVoice: localVoice,
      debug: debug,
    );

    final runRustTool =
        Platform.isWindows ? 'run_build_tool.cmd' : 'run_build_tool.sh';

    final packagePath = (await Isolate.resolvePackageUri(
            Uri.parse('package:build_tool/buildtool.dart')))!
        .toFilePath();
    final selfPath = path.canonicalize(path.join(
      packagePath,
      '..',
      '..',
      '..',
      runRustTool,
    ));

    // Make sure that run_build_tool is working properly even initially launched directly
    // through dart run.
    final toolTempDir =
        Platform.environment['CARGOKIT_TOOL_TEMP_DIR'] ?? targetTempDir;

    return {
      arKey: arValue,
      ccKey: ccValue,
      cfFlagsKey: cFlagsValue,
      cxxKey: cxxValue,
      cxxFlagsKey: cxxFlagsValue,
      ranlibKey: ranlibValue,
      rustFlagsKey: rustFlagsValue,
      linkerKey: selfPath,
      // Recognized by main() so we know when we're acting as a wrapper
      '_CARGOKIT_NDK_LINK_TARGET': targetArg,
      '_CARGOKIT_NDK_LINK_CLANG': ccValue,
      'CARGOKIT_TOOL_TEMP_DIR': toolTempDir,
    };
  }

  // Workaround for libgcc missing in NDK23, inspired by cargo-ndk.
  //
  // CPU/feature pins apply ONLY when this build carries
  // `--features local-voice` (Wellness debug today): xn's kernels are
  // chosen at compile time (same recipe as xn-ptts/android/build.sh:
  // ARMv8.2 dotprod+fp16 on arm64, x86-64-v2 on the emulator ABI —
  // no AVX2 guarantee there). Every other build — Wear, Invest,
  // Wellness release — stays at the plain target baseline, since
  // dotprod/fp16 are not in arm64's baseline and watches like the
  // Snapdragon Wear 4100/W5 (Cortex-A53) would trap with SIGILL.
  // 16 KB page alignment and --hash-style=both stay on every 64-bit
  // target; strip=symbols stays out of debug builds so native
  // backtraces keep names.
  String _androidRustFlags(
    String buildDir,
    Version ndkVersion,
    Target target, {
    required bool localVoice,
    required bool debug,
  }) {
    final workaroundDir = path.join(
      buildDir,
      'cargokit',
      'libgcc_workaround',
      '${ndkVersion.major}',
    );
    Directory(workaroundDir).createSync(recursive: true);
    if (ndkVersion.major >= 23) {
      File(path.join(workaroundDir, 'libgcc.a'))
          .writeAsStringSync('INPUT(-lunwind)');
    } else {
      // Other way around, untested, forward libgcc.a from libunwind once Rust
      // gets updated for NDK23+.
      File(path.join(workaroundDir, 'libunwind.a'))
          .writeAsStringSync('INPUT(-lgcc)');
    }

    var rustFlags = (Platform.environment['CARGO_ENCODED_RUSTFLAGS'] ?? '')
        .replaceAll('\x1f', ' ')
        .trim();
    if (rustFlags.isNotEmpty) rustFlags = '$rustFlags ';
    rustFlags = '$rustFlags-L $workaroundDir';
    if (["arm64-v8a", "x86_64"].contains(target.android)) {
      rustFlags = '$rustFlags -C link-arg=-Wl,--hash-style=both'
          ' -C link-arg=-Wl,-z,max-page-size=16384';
      if (!debug) rustFlags = '$rustFlags -C strip=symbols';
    }
    if (localVoice) {
      if (target.rust == 'aarch64-linux-android') {
        rustFlags = '$rustFlags -C target-cpu=generic'
            ' -C target-feature=+dotprod,+fp16';
      } else if (target.rust == 'x86_64-linux-android') {
        rustFlags = '$rustFlags -C target-cpu=x86-64-v2';
      }
    }
    return rustFlags;
  }
}
