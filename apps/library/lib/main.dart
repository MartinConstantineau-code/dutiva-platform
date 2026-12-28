import 'package:dutiva_design/frame.dart' show keepSemanticsOn;
import 'package:dutiva_design/places.dart' show useAppPathUrls;

import 'dart:async';

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_design/wheel_glide.dart';
import 'package:dutiva_vault/dutiva_vault.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dutiva_notice/background.dart' show initBackgroundLook;
import 'package:dutiva_web/web_vault.dart'
    show flushProductWebVault, replaceWebVaultKey, takeOverVault;

import 'app.dart';
import 'background_look.dart';
import 'core_port.dart';
import 'device_keys.dart';
import 'device_state.dart';
import 'files.dart';
import 'first_run.dart';
import 'portable.dart';
import 'web_core.dart';
import 'workspace.dart';

/// Library's keychain entries stay apart from every other product
/// (ADR-0002). The store entry is only a migration fallback: the database
/// key is derived from the library key, so the recovery code opens both
/// metadata and items after the platform key store is lost.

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
  String? portableEndpoint;
  final kept = <String, String?>{};
  try {
    theme = await store.getString(themeKey);
    language = await store.getString(languageKey);
    keyNotice = await store.getString(keyNoticeKey);
    portableEndpoint = await store.getString(portableEndpointKey);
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
  final portable = PortablePairing(
    endpoint: portableEndpoint,
    writeEndpoint: (endpoint) => endpoint == null
        ? store.remove(portableEndpointKey)
        : store.setString(portableEndpointKey, endpoint),
    validateEndpoint: (endpoint) async {
      await _initRust();
      return LibraryCore.portableEndpointBase(endpointUrl: endpoint);
    },
  );
  Future<Workspace> boot() => _boot(portable);

  // The look while the app is closed, scheduled where the member turned it on.
  await initBackgroundLook(backgroundLookDispatcher);
  GlideBinding.appReducedMotion = () => prefs.access.reduceMotion;
  final firstRunOffered = await firstRunRestoreOffered();
  final firstRunGate = Completer<void>();
  var firstRunReleased = false;
  void releaseFirstRun() {
    if (firstRunReleased) return;
    firstRunReleased = true;
    firstRunGate.complete();
  }

  runApp(
    LibraryApp(
      boot: firstRunOffered ? firstRunGate.future.then((_) => boot()) : boot(),
      firstRunRestore: firstRunOffered ? firstRunRestore(_initRust) : null,
      firstRunReady: releaseFirstRun,
      reboot: boot,
      portable: portable,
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
          : (bytes) => _writeDeviceKey(libraryItemsKeyName, bytes),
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

/// Opens the shelf. Without a configured project or portable endpoint the
/// core opens with no backend, every item on this device; a configured build
/// uses Library's own backend unless the person chose a portable endpoint.
Future<Workspace> _boot(PortablePairing portable) async {
  await _initRust();
  final portableEndpoint = portable.endpoint.trim();
  final LibraryCore core;
  if (kIsWeb) {
    // The browser keeps the store snapshot and its keys its own way
    // (ADR-0008); the store key itself is only migration input now.
    core = portableEndpoint.isNotEmpty
        ? await openWebCore(portableEndpoint: portableEndpoint)
        : _supabaseUrl.isEmpty || _anonKey.isEmpty
        ? await openWebCore()
        : await openWebCore(supabaseUrl: _supabaseUrl, anonKey: _anonKey);
  } else {
    final dir = await getApplicationSupportDirectory();
    final dbPath = '${dir.path}/library.db';
    final libraryKey = await nativeVaultKey(keyName: libraryItemsKeyName);
    final key = await legacyLibraryStoreKey();
    core = portableEndpoint.isNotEmpty
        ? await LibraryCore.openPortable(
            dbPath: dbPath,
            key: key,
            libraryKey: libraryKey,
            endpointUrl: portableEndpoint,
          )
        : _supabaseUrl.isEmpty || _anonKey.isEmpty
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
    flushVault: kIsWeb ? () => flushProductWebVault('library') : null,
    saveLibraryKey: kIsWeb
        ? (bytes) => replaceWebVaultKey('library-items', bytes)
        : (bytes) => _writeDeviceKey(libraryItemsKeyName, bytes),
    hostedOffered: portableEndpoint.isEmpty && _supabaseUrl.isNotEmpty && _anonKey.isNotEmpty,
    syncUploadsOffered:
        portableEndpoint.isNotEmpty || (_supabaseUrl.isNotEmpty && _anonKey.isNotEmpty),
  );
  if (portable.hasSetup) {
    try {
      final secret = portable.pairingSecret;
      if (secret != null && secret.isNotEmpty && await core.signedInEmail() == null) {
        await workspace.pairPortable(secret);
        portable.notePaired();
      }
      // Registration is deliberately not automatic: it is the first key-bound
      // ciphertext. The person may still need to adopt this library's recovery
      // code or complete device transfer before finishing it in Settings.
      final registration = await core.libraryDeviceRegistration();
      if (registration?.registered == true) portable.noteComplete();
    } on Object catch (e) {
      portable.noteFailed(e);
    }
  }
  await workspace.load();
  workspace.startRecompaction();
  return workspace;
}

/// Writes a recovered or transferred 32-byte key to the platform's secure
/// store, in the same form the shared native-key helper reads.
Future<void> _writeDeviceKey(String name, Uint8List bytes) =>
    writeNativeVaultKey(keyName: name, key: bytes);
