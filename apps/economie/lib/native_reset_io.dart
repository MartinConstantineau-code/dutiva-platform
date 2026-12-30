// Cryptographic leave/erase support for the native vault. Économie closes the
// erased generation, deletes that generation's secure-store key and ciphertext,
// then opens a fresh generation. A ciphertext whose random key is gone is unrecoverable;
// the file cleanup is repeated on later launches because desktop platforms may
// keep an open file busy during the erase flow itself.

import 'dart:io';

import 'package:dutiva_bridge/economie.dart';
import 'package:dutiva_vault/dutiva_vault.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const nativeVaultGenerationKey = 'economie.vault.generation';
const nativeVaultPendingGenerationKey = 'economie.vault.pending_generation';
const nativeVaultBaseKeyName = 'dutiva.economie.db_key.v1';

String nativeVaultKeyName(int generation) =>
    generation == 0 ? nativeVaultBaseKeyName : '$nativeVaultBaseKeyName.g$generation';

String nativeVaultFileName(int generation) =>
    generation == 0 ? 'economie.db' : 'economie-$generation.db';

Future<int> readNativeVaultGeneration() async {
  try {
    final prefs = SharedPreferencesAsync();
    final pending = int.tryParse(await prefs.getString(nativeVaultPendingGenerationKey) ?? '');
    if (pending != null) return pending;
    return int.tryParse(await prefs.getString(nativeVaultGenerationKey) ?? '') ?? 0;
  } on Object {
    return 0;
  }
}

Future<void> writeNativeVaultGeneration(int generation) =>
    SharedPreferencesAsync().setString(nativeVaultGenerationKey, '$generation');

/// Marks the replacement generation before destructive retirement starts. If
/// the device stops mid-erase, the next launch continues from this generation
/// instead of reopening ciphertext that was meant to be retired.
Future<void> writeNativeVaultPendingGeneration(int generation) =>
    SharedPreferencesAsync().setString(nativeVaultPendingGenerationKey, '$generation');

Future<void> clearNativeVaultPendingGeneration() =>
    SharedPreferencesAsync().remove(nativeVaultPendingGenerationKey);

Future<String> _vaultPath(int generation) async {
  final dir = await getApplicationSupportDirectory();
  return '${dir.path}/${nativeVaultFileName(generation)}';
}

Future<void> _deleteVaultFiles(int generation) async {
  final path = await _vaultPath(generation);
  for (final suffix in const ['', '-wal', '-shm', '-journal']) {
    try {
      final file = File('$path$suffix');
      if (await file.exists()) await file.delete();
    } on Object {
      // Cleanup repeats on the next launch. The generation key is the
      // cryptographic erasure boundary; this is ciphertext removal only.
    }
  }
}

Future<void> _cleanupRetiredGenerations(int currentGeneration) async {
  for (var generation = 0; generation < currentGeneration; generation += 1) {
    await _deleteVaultFiles(generation);
    await deleteNativeVaultKey(keyName: nativeVaultKeyName(generation));
  }
}

/// Opens the current native generation after best-effort ciphertext cleanup
/// for generations already retired by a completed erase.
Future<EconomieCore> _openGeneration(int generation) async {
  final key = await nativeVaultKey(keyName: nativeVaultKeyName(generation));
  final dir = await getApplicationSupportDirectory();
  return EconomieCore.open(dbPath: '${dir.path}/${nativeVaultFileName(generation)}', key: key);
}

Future<EconomieCore> openNativeEconomieVault(int generation) async {
  if (generation > 0) await _cleanupRetiredGenerations(generation);
  return _openGeneration(generation);
}

/// Opens the next generation without touching retired generations. The erase
/// flow calls this only after the old generation has closed and its key has
/// been retired.
Future<EconomieCore> openReplacementNativeEconomieVault(int generation) =>
    _openGeneration(generation);

/// Retires one old generation before its replacement opens. Secure-key
/// deletion is required; ciphertext deletion is best-effort and retried on
/// later launches.
Future<void> retireNativeVault(int generation) async {
  await deleteNativeVaultKey(keyName: nativeVaultKeyName(generation));
  await _deleteVaultFiles(generation);
}
