import 'package:dutiva_design/frame.dart' show keepSemanticsOn;
import 'package:dutiva_design/places.dart' show useAppPathUrls;

import 'dart:async';
import 'dart:math';

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_design/wheel_glide.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dutiva_notice/background.dart' show initBackgroundLook;

import 'app.dart';
import 'background_look.dart';
import 'core_port.dart';
import 'device_state.dart';
import 'files.dart';
import 'web_core.dart';
import 'workspace.dart';

/// Library's two keys, each under its own name: the products share no
/// keychain entry (ADR-0002). The store's opens the encrypted database;
/// the library's opens the items and is never written by the core.
const _storeKeyName = 'dutiva.library.db_key.v1';
const _libraryKeyName = 'dutiva.library.items_key.v1';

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
  runApp(LibraryApp(boot: _boot(), prefs: prefs, web: kIsWeb));
}

/// Opens the shelf. No project yet (ADR-0028, decision 1): the core opens
/// with no backend, every item on this device.
Future<Workspace> _boot() async {
  await RustLibLibrary.init();
  final LibraryCore core;
  if (kIsWeb) {
    // The browser keeps the store and both keys its own way (ADR-0008).
    core = await openWebCore();
  } else {
    final dir = await getApplicationSupportDirectory();
    core = await LibraryCore.openLibrary(
      dbPath: '${dir.path}/library.db',
      key: await _deviceKey(_storeKeyName),
      libraryKey: await _deviceKey(_libraryKeyName),
    );
  }
  final workspace = Workspace(
    BridgeCore(core),
    shelfFiles(),
    plainOut(),
    kept: storageKept,
    device: platformDevice(),
  );
  await workspace.load();
  workspace.startRecompaction();
  return workspace;
}

/// A 32-byte key made once per install, kept only in the platform's
/// secure store.
Future<Uint8List> _deviceKey(String name) async {
  const storage = FlutterSecureStorage();
  var hex = await storage.read(key: name);
  if (hex == null || hex.length != 64) {
    final rng = Random.secure();
    hex = List.generate(32, (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    await storage.write(key: name, value: hex);
  }
  return Uint8List.fromList(
    List.generate(32, (i) => int.parse(hex!.substring(i * 2, i * 2 + 2), radix: 16)),
  );
}
