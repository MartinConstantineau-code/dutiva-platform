// Library's two native key-store entries. The current library key opens the
// vault; the older store key is only migration input for vaults written before
// that derivation existed.

import 'dart:typed_data';

import 'package:dutiva_vault/dutiva_vault.dart';

/// The pre-migration encrypted-store key entry.
const libraryStoreKeyName = 'dutiva.library.db_key.v1';

/// The current Library item/store key entry.
const libraryItemsKeyName = 'dutiva.library.items_key.v1';

/// The pre-migration store key if this device already has a valid one. Absent
/// or malformed bytes are not rewritten: a migrated vault does not need them,
/// and a random stand-in cannot open a legacy vault either. Malformed legacy
/// material therefore stays untouched; genuine key-store failures still fail
/// closed before the vault is opened.
Future<Uint8List> legacyLibraryStoreKey({
  Future<bool> Function()? secretServiceAvailable,
  Future<Uint8List?> Function()? readKey,
}) async {
  final read =
      readKey ??
      () => readNativeVaultKey(
        keyName: libraryStoreKeyName,
        secretServiceAvailable: secretServiceAvailable,
      );
  try {
    return await read() ?? Uint8List(32);
  } on NativeKeyStoreFailure catch (failure) {
    if (failure.code != 'malformed_key') rethrow;
    return Uint8List(32);
  }
}
