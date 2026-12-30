// Browser builds never manipulate the native vault files directly.

import 'package:dutiva_bridge/economie.dart';

/// Native vault generations are unavailable outside dart:io builds.
Future<int> readNativeVaultGeneration() async => 0;

/// Native vault generations are unavailable outside dart:io builds.
Future<void> writeNativeVaultGeneration(int generation) async {}

/// Native vault generations are unavailable outside dart:io builds.
Future<void> writeNativeVaultPendingGeneration(int generation) async {}

/// Native vault generations are unavailable outside dart:io builds.
Future<void> clearNativeVaultPendingGeneration() async {}

/// Native vault opening is unavailable outside dart:io builds.
Future<EconomieCore> openNativeEconomieVault(int generation) =>
    throw UnsupportedError('native vault opening is unavailable in this build');

/// Native replacement opening is unavailable outside dart:io builds.
Future<EconomieCore> openReplacementNativeEconomieVault(int generation) =>
    throw UnsupportedError('native vault opening is unavailable in this build');

/// Native vault retirement is unavailable outside dart:io builds.
Future<void> retireNativeVault(int generation) =>
    throw UnsupportedError('native vault retirement is unavailable in this build');
