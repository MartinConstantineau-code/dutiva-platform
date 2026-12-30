import 'dart:math';

import 'package:dutiva_vault/dutiva_vault.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';

class CountingRandom implements Random {
  var next = 0;

  @override
  bool nextBool() => nextInt(2) == 1;

  @override
  double nextDouble() => nextInt(256) / 256;

  @override
  int nextInt(int max) {
    final value = next % max;
    next += 1;
    return value;
  }
}

class LockedTestStore extends TestFlutterSecureStoragePlatform {
  LockedTestStore(super.data);

  @override
  Future<String?> read({required String key, required Map<String, String> options}) {
    throw PlatformException(code: 'KeyringLocked');
  }
}

Future<bool> servicePresent() async => true;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('vault key hex parses exactly 32 bytes', () {
    final hex = List.generate(32, (i) => i.toRadixString(16).padLeft(2, '0')).join();
    expect(nativeVaultKeyBytesFromHex(hex), List.generate(32, (i) => i));
    expect(nativeVaultKeyBytesFromHex(hex.toUpperCase()), List.generate(32, (i) => i));
  });

  test('vault key hex fails closed outside the exact written shape', () {
    for (final malformed in ['', '0' * 63, '0' * 65, 'g' * 64]) {
      expect(
        () => nativeVaultKeyBytesFromHex(malformed),
        throwsA(
          isA<NativeKeyStoreFailure>()
              .having((failure) => failure.operation, 'operation', 'read')
              .having((failure) => failure.code, 'code', 'malformed_key'),
        ),
      );
    }
  });

  test('absent vault key is generated once as lowercase 64-digit hexadecimal', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final random = CountingRandom();
    final first = await nativeVaultKey(
      keyName: 'key',
      random: random,
      secretServiceAvailable: servicePresent,
    );
    expect(first.length, 32);
    final raw = await const FlutterSecureStorage().read(key: 'key');
    expect(raw, matches(r'^[0-9a-f]{64}$'));
    final second = await nativeVaultKey(keyName: 'key', secretServiceAvailable: servicePresent);
    expect(second, first);
  });

  test('malformed vault key material is never overwritten', () async {
    FlutterSecureStorage.setMockInitialValues({'key': 'bad'});
    await expectLater(
      nativeVaultKey(keyName: 'key', secretServiceAvailable: servicePresent),
      throwsA(
        isA<NativeKeyStoreFailure>()
            .having((failure) => failure.operation, 'operation', 'read')
            .having((failure) => failure.code, 'code', 'malformed_key'),
      ),
    );
    expect(await const FlutterSecureStorage().read(key: 'key'), 'bad');
  });

  test('an unavailable Linux secret service fails before the platform plugin', () async {
    FlutterSecureStorage.setMockInitialValues({});
    await expectLater(
      nativeVaultKey(keyName: 'key', secretServiceAvailable: () async => false),
      throwsA(
        isA<NativeKeyStoreFailure>()
            .having((failure) => failure.operation, 'operation', 'read')
            .having((failure) => failure.code, 'code', 'secret_service_unavailable'),
      ),
    );
    expect(await const FlutterSecureStorage().read(key: 'key'), isNull);
  });

  test('deleting a vault key removes existing material and tolerates prior erasure', () async {
    FlutterSecureStorage.setMockInitialValues({'key': '0' * 64});
    await deleteNativeVaultKey(keyName: 'key', secretServiceAvailable: servicePresent);
    expect(await const FlutterSecureStorage().read(key: 'key'), isNull);
    await deleteNativeVaultKey(keyName: 'key', secretServiceAvailable: servicePresent);
  });

  test('delete fails closed when the Linux secret service is unavailable', () async {
    FlutterSecureStorage.setMockInitialValues({'key': '0' * 64});
    await expectLater(
      deleteNativeVaultKey(keyName: 'key', secretServiceAvailable: () async => false),
      throwsA(
        isA<NativeKeyStoreFailure>()
            .having((failure) => failure.operation, 'operation', 'delete')
            .having((failure) => failure.code, 'code', 'secret_service_unavailable'),
      ),
    );
    expect(await const FlutterSecureStorage().read(key: 'key'), '0' * 64);
  });

  test('platform key-store errors stay distinct from vault corruption', () async {
    FlutterSecureStoragePlatform.instance = LockedTestStore({});
    await expectLater(
      readNativeVaultKey(keyName: 'key', secretServiceAvailable: servicePresent),
      throwsA(
        isA<NativeKeyStoreFailure>()
            .having((failure) => failure.operation, 'operation', 'read')
            .having((failure) => failure.code, 'code', 'KeyringLocked'),
      ),
    );
  });
}
