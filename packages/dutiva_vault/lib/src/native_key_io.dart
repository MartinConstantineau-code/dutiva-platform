// Native vault keys live only in the platform's secure store. A store error
// or malformed key is not evidence that the encrypted copy is corrupt: both
// fail closed as a key-store failure, never as permission to erase the copy.

import 'dart:io' show File, Platform;
import 'dart:math';

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'native_key_common.dart';

export 'native_key_common.dart';

String _hexFromKey(Uint8List key) =>
    key.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

NativeKeyStoreFailure _storeFailure(String operation, Object error) {
  final code = error is PlatformException ? error.code : error.runtimeType.toString();
  return NativeKeyStoreFailure(operation, code);
}

/// Whether libsecret's service-backed Linux path is expected to answer. The
/// Linux secure-storage plugin can abort the process when the service is
/// absent, so the product must make that environment decision before touching
/// the plugin. Sandbox file-backend and explicit `SECRET_BACKEND=file` cases
/// are left to the plugin, matching its own backend rules.
Future<bool> _linuxSecretServiceAvailable() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.linux) return true;
  final backend = Platform.environment['SECRET_BACKEND'];
  if (backend == 'file') return true;

  DBusClient? client;
  var servicePresent = false;
  try {
    client = DBusClient.session();
    servicePresent = await client.nameHasOwner('org.freedesktop.secrets');
  } on Object {
    servicePresent = false;
  } finally {
    try {
      await client?.close();
    } on Object {
      // A closing failure is still an unavailable service probe.
    }
  }

  if (servicePresent) return true;
  if (backend == 'service') return false;
  final sandboxed =
      File('/.flatpak-info').existsSync() ||
      (Platform.environment['SNAP_NAME']?.isNotEmpty ?? false);
  // In a Flatpak or Snap without the service, libsecret's Simple API can use
  // the portal file backend. Outside that backend, absence is fail-closed.
  return sandboxed;
}

Future<bool> _serviceAvailable(Future<bool> Function()? probe) async {
  try {
    return await (probe ?? _linuxSecretServiceAvailable)();
  } on Object {
    return false;
  }
}

/// Reads an existing native vault key, or returns null when the key has never
/// been written. Platform-store failures and malformed key material throw
/// [NativeKeyStoreFailure]; neither is treated as an absent key.
Future<Uint8List?> readNativeVaultKey({
  required String keyName,
  FlutterSecureStorage? storage,
  Future<bool> Function()? secretServiceAvailable,
}) async {
  if (!await _serviceAvailable(secretServiceAvailable)) {
    throw const NativeKeyStoreFailure('read', 'secret_service_unavailable');
  }
  final store = storage ?? const FlutterSecureStorage();
  final String? hex;
  try {
    hex = await store.read(key: keyName);
  } on Object catch (error) {
    throw _storeFailure('read', error);
  }
  if (hex == null) return null;
  return nativeVaultKeyBytesFromHex(hex);
}

/// Writes exactly 32 bytes of generated key material as lowercase hexadecimal.
Future<void> writeNativeVaultKey({
  required String keyName,
  required Uint8List key,
  FlutterSecureStorage? storage,
  Future<bool> Function()? secretServiceAvailable,
}) async {
  if (key.length != 32) throw ArgumentError.value(key.length, 'key.length', 'must be 32');
  if (!await _serviceAvailable(secretServiceAvailable)) {
    throw const NativeKeyStoreFailure('write', 'secret_service_unavailable');
  }
  final store = storage ?? const FlutterSecureStorage();
  try {
    await store.write(key: keyName, value: _hexFromKey(key));
  } on Object catch (error) {
    throw _storeFailure('write', error);
  }
}

/// Deletes a native vault key after explicit destructive erasure. Missing key
/// material is already erased for this purpose; platform-store failures throw.
Future<void> deleteNativeVaultKey({
  required String keyName,
  FlutterSecureStorage? storage,
  Future<bool> Function()? secretServiceAvailable,
}) async {
  if (!await _serviceAvailable(secretServiceAvailable)) {
    throw const NativeKeyStoreFailure('delete', 'secret_service_unavailable');
  }
  final store = storage ?? const FlutterSecureStorage();
  try {
    await store.delete(key: keyName);
  } on Object catch (error) {
    throw _storeFailure('delete', error);
  }
}

/// Reads the install's native vault key or generates and writes one when it
/// is absent. Existing malformed material is never overwritten.
Future<Uint8List> nativeVaultKey({
  required String keyName,
  FlutterSecureStorage? storage,
  Random? random,
  Future<bool> Function()? secretServiceAvailable,
}) async {
  final existing = await readNativeVaultKey(
    keyName: keyName,
    storage: storage,
    secretServiceAvailable: secretServiceAvailable,
  );
  if (existing != null) return existing;
  final rng = random ?? Random.secure();
  final key = Uint8List.fromList(List.generate(32, (_) => rng.nextInt(256)));
  await writeNativeVaultKey(
    keyName: keyName,
    key: key,
    storage: storage,
    secretServiceAvailable: secretServiceAvailable,
  );
  return key;
}
