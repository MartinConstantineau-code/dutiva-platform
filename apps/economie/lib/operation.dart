// Opaque operation identifiers for exact core mutations. They are locally
// random UUID-shaped identifiers; the core's receipt table owns idempotence.

import 'dart:convert';
import 'dart:math';

String newOperationId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
      '${hex.substring(16, 20)}-${hex.substring(20)}';
}

/// A deterministic operation identifier for one exact setup payload. Wizard
/// retries can then reuse the core's receipts instead of duplicating records,
/// while changed input intentionally becomes a different operation.
String stableOperationId(String seed) {
  final first = _fnv1a64(seed, 'cbf29ce484222325');
  final second = _fnv1a64(seed, '84222325cbf29ce4');
  final combined = ((first << 64) | second).toRadixString(16).padLeft(32, '0');
  return 'setup-$combined';
}

BigInt _fnv1a64(String seed, String offset) {
  final mask = (BigInt.one << 64) - BigInt.one;
  final prime = BigInt.from(0x100000001b3);
  var hash = BigInt.parse(offset, radix: 16);
  for (final byte in utf8.encode(seed)) {
    hash = (hash ^ BigInt.from(byte)) & mask;
    hash = (hash * prime) & mask;
  }
  return hash;
}
