// Shared key-shape and failure types for native vault keys. Key material is
// never logged or included in the failure.

import 'dart:typed_data';

/// The platform key store could not be read or written, or the stored key is
/// not the exact key shape the app wrote. This is distinct from an encrypted
/// vault that its valid key cannot open.
class NativeKeyStoreFailure implements Exception {
  const NativeKeyStoreFailure(this.operation, this.code);

  /// The key-store operation that failed: `read`, `write` or `delete`.
  final String operation;

  /// The platform error code, or a local fail-closed code such as
  /// `malformed_key`. This is diagnostic only; it carries no key material.
  final String code;

  @override
  String toString() => 'NativeKeyStoreFailure($operation, $code)';
}

/// Parses the exact 32-byte lowercase-or-uppercase hexadecimal key shape the
/// apps write. Anything else fails closed rather than being truncated or
/// silently replaced.
Uint8List nativeVaultKeyBytesFromHex(String hex) {
  if (hex.length != 64 || !_keyHexShape.hasMatch(hex)) {
    throw const NativeKeyStoreFailure('read', 'malformed_key');
  }
  return Uint8List.fromList(
    List.generate(32, (i) => int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16)),
  );
}

final _keyHexShape = RegExp(r'^[0-9a-fA-F]{64}$');
