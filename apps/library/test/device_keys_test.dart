import 'dart:typed_data';

import 'package:dutiva_library/device_keys.dart';
import 'package:dutiva_vault/dutiva_vault.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('an absent legacy Library migration key uses inert zero bytes', () async {
    expect(await legacyLibraryStoreKey(readKey: () async => null), List.filled(32, 0));
  });

  test(
    'a malformed legacy Library migration key is preserved and not needed after migration',
    () async {
      var reads = 0;
      final key = await legacyLibraryStoreKey(
        readKey: () async {
          reads += 1;
          throw const NativeKeyStoreFailure('read', 'malformed_key');
        },
      );
      expect(key, List.filled(32, 0));
      expect(reads, 1);
    },
  );

  test('a valid legacy Library migration key is reused exactly', () async {
    final stored = Uint8List.fromList(List.generate(32, (i) => i));
    expect(await legacyLibraryStoreKey(readKey: () async => stored), stored);
  });

  test('a genuine key-store failure still fails closed', () async {
    await expectLater(
      legacyLibraryStoreKey(
        readKey: () async => throw const NativeKeyStoreFailure('read', 'KeyringLocked'),
      ),
      throwsA(
        isA<NativeKeyStoreFailure>().having((failure) => failure.code, 'code', 'KeyringLocked'),
      ),
    );
  });
}
