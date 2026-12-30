// Browser builds never open the platform key store directly. The native
// implementation is behind the dart.library.io conditional export.

import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

export 'native_key_common.dart';

/// Reads an existing native vault key. Unsupported without dart:io.
Future<Uint8List?> readNativeVaultKey({
  required String keyName,
  FlutterSecureStorage? storage,
  Future<bool> Function()? secretServiceAvailable,
}) => throw UnsupportedError('native vault keys are unavailable in this build');

/// Writes a native vault key. Unsupported without dart:io.
Future<void> writeNativeVaultKey({
  required String keyName,
  required Uint8List key,
  FlutterSecureStorage? storage,
  Future<bool> Function()? secretServiceAvailable,
}) => throw UnsupportedError('native vault keys are unavailable in this build');

/// Deletes a native vault key. Unsupported without dart:io.
Future<void> deleteNativeVaultKey({
  required String keyName,
  FlutterSecureStorage? storage,
  Future<bool> Function()? secretServiceAvailable,
}) => throw UnsupportedError('native vault keys are unavailable in this build');

/// Reads or generates a native vault key. Unsupported without dart:io.
Future<Uint8List> nativeVaultKey({
  required String keyName,
  FlutterSecureStorage? storage,
  Random? random,
  Future<bool> Function()? secretServiceAvailable,
}) => throw UnsupportedError('native vault keys are unavailable in this build');
