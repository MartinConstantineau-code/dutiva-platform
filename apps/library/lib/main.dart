import 'package:dutiva_design/frame.dart' show keepSemanticsOn;
import 'package:dutiva_design/places.dart' show useAppPathUrls;

import 'dart:async';
import 'dart:math';

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_design/wheel_glide.dart';
import 'package:dutiva_vault/dutiva_vault.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dutiva_notice/background.dart' show initBackgroundLook;
import 'package:dutiva_web/web_vault.dart' show replaceWebVaultKey, takeOverVault;

import 'app.dart';
import 'background_look.dart';
import 'core_port.dart';
import 'device_state.dart';
import 'files.dart';
import 'web_core.dart';
import 'workspace.dart';

/// Library's keychain entries stay apart from every other product
/// (ADR-0002). The store entry is only a migration fallback: the database
/// key is derived from the library key, so the recovery code opens both
/// metadata and items after the platform key store is lost.
const _storeKeyName = 'dutiva.library.db_key.v1';
const _libraryKeyName = 'dutiva.library.items_key.v1';

/// Library's own Supabase project, from the build, never from source:
/// `flutter run --dart-define=SUPABASE_URL=… --dart-define=SUPABASE_ANON_KEY=…`.
const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

Future<void> main() async {
  GlideBinding.ensureInitialized();
  // Each page its own address under /app, and the page's text readable by
  // the browser from the first frame (the desktop audit, 2026-11-30).
  useAppPathUrls();
  keepSemanticsOn();
  // Edge to edge, as native apps draw; each screen keeps clear of the bars.
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  // Read before the first frame, so the app opens in the chosen theme and
  // language; a preferences failure falls back to the system's.
  final store = SharedPreferencesAsync();
  String? theme;
  String? language;
  String? keyNotice;
  final kept = <String, String?>{};
  try {
    theme = await store.getString(themeKey);
    language = await store.getString(languageKey);
    keyNotice = await store.getString(keyNoticeKey);
    for (final s in AccessSetting.values) {
      kept[s.key(prefsApp)] = await store.getString(s.key(prefsApp));
    }
  } on Object catch (e) {
    debugPrint('library: preferences unavailable: ${e.runtimeType}');
  }
  final prefs = Prefs.fromStored(
    theme: theme,
    language: language,
    keyNotice: keyNotice,
    access: AccessSettings.fromStored((k) => kept[k], prefsApp),
    write: (key, value) => value == null ? store.remove(key) : store.setString(key, value),
  );
  // The look while the app is closed, scheduled where the member turned it on.
  await initBackgroundLook(backgroundLookDispatcher);
  GlideBinding.appReducedMotion = () => prefs.access.reduceMotion;
  runApp(
    LibraryApp(
      boot: _boot(),
      reboot: _boot,
      quarantineDeviceCopy: kIsWeb
          ? null
          : () async => quarantineNativeVault(await deviceVaultPath('library.db')),
      writeLibraryKey: kIsWeb
          ? (bytes) async {
              await replaceWebVaultKey('library-items', bytes);
              // The failed open already holds this window's vault lock. A
              // reload releases it; the new window takes it cleanly.
              takeOverVault('library');
            }
          : (bytes) => _writeDeviceKey(_libraryKeyName, bytes),
      prefs: prefs,
      web: kIsWeb,
      hosted: _supabaseUrl.isNotEmpty && _anonKey.isNotEmpty,
    ),
  );
}

Future<void>? _rustInit;

/// The bridge is process-global: opening again after a recovered key must
/// not initialize it again.
Future<void> _initRust() async {
  final running = _rustInit;
  if (running != null) return running;
  final starting = RustLibLibrary.init();
  _rustInit = starting;
  try {
    await starting;
  } on Object {
    if (identical(_rustInit, starting)) _rustInit = null;
    rethrow;
  }
}

/// Opens the shelf. Without a configured project the core opens with no
/// backend, every item on this device; a configured build uses Library's own.
Future<Workspace> _boot() async {
  await _initRust();
  final LibraryCore core;
  if (kIsWeb) {
    // The browser keeps the store snapshot and its keys its own way
    // (ADR-0008); the store key itself is only migration input now.
    core = _supabaseUrl.isEmpty || _anonKey.isEmpty
        ? await openWebCore()
        : await openWebCore(supabaseUrl: _supabaseUrl, anonKey: _anonKey);
  } else {
    final dir = await getApplicationSupportDirectory();
    final dbPath = '${dir.path}/library.db';
    final key = await _legacyStoreKey();
    final libraryKey = await _deviceKey(_libraryKeyName);
    core = _supabaseUrl.isEmpty || _anonKey.isEmpty
        ? await LibraryCore.openLibrary(dbPath: dbPath, key: key, libraryKey: libraryKey)
        : await LibraryCore.openHosted(
            dbPath: dbPath,
            key: key,
            libraryKey: libraryKey,
            url: _supabaseUrl,
            anonKey: _anonKey,
          );
  }
  final workspace = Workspace(
    BridgeCore(core),
    shelfFiles(),
    plainOut(),
    kept: storageKept,
    device: platformDevice(),
    saveLibraryKey: kIsWeb
        ? (bytes) => replaceWebVaultKey('library-items', bytes)
        : (bytes) => _writeDeviceKey(_libraryKeyName, bytes),
    hostedOffered: _supabaseUrl.isNotEmpty && _anonKey.isNotEmpty,
  );
  await workspace.load();
  workspace.startRecompaction();
  return workspace;
}

/// Writes a recovered or transferred 32-byte key to the platform's secure
/// store, in the same form `_deviceKey` reads.
Future<void> _writeDeviceKey(String name, Uint8List bytes) async {
  if (bytes.length != 32) throw ArgumentError.value(bytes.length, 'bytes', 'key_length');
  const storage = FlutterSecureStorage();
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  await storage.write(key: name, value: hex);
}

/// A platform-store key's bytes, or null when its text is not 32 bytes of hex.
Uint8List? _keyFromHex(String? hex) {
  if (hex == null || !RegExp('^[0-9a-fA-F]{64}\$').hasMatch(hex)) return null;
  return Uint8List.fromList(
    List.generate(32, (i) => int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16)),
  );
}

/// The pre-migration store key if this device already has one. Absent or
/// corrupt bytes are not rewritten: a migrated vault does not need them,
/// and a random stand-in cannot open a legacy vault either.
Future<Uint8List> _legacyStoreKey() async {
  final key = _keyFromHex(await const FlutterSecureStorage().read(key: _storeKeyName));
  return key ?? Uint8List(32);
}

/// A 32-byte key made once per install, kept only in the platform's
/// secure store.
Future<Uint8List> _deviceKey(String name) async {
  const storage = FlutterSecureStorage();
  final kept = _keyFromHex(await storage.read(key: name));
  if (kept != null) return kept;
  final rng = Random.secure();
  final hex = List.generate(32, (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  await storage.write(key: name, value: hex);
  return _keyFromHex(hex)!;
}
