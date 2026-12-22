import 'package:dutiva_design/frame.dart' show keepSemanticsOn;
import 'package:dutiva_design/places.dart' show useAppPathUrls;

import 'dart:async';
import 'dart:math';

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_design/wheel_glide.dart';
import 'package:dutiva_bridge/press.dart';
import 'package:dutiva_design/hr.dart' show registerHrFontLicenses;
import 'package:dutiva_vault/dutiva_vault.dart';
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
import 'web_core.dart';
import 'workspace.dart';

/// Press's own Supabase project, from the build, never from source:
/// `flutter run --dart-define=SUPABASE_URL=… --dart-define=SUPABASE_ANON_KEY=…`.
/// Never another product's (ADR-0002).
const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

/// Its own key, under its own name: the products share no keychain entry.
const _keyName = 'dutiva.press.db_key.v1';

Future<void> main() async {
  GlideBinding.ensureInitialized();
  // Each page its own address under /app, and the page's text readable by
  // the browser from the first frame (the desktop audit, 2026-11-30).
  useAppPathUrls();
  keepSemanticsOn();
  // Lora, the title face (ADR-0017, point 3): its licence on the licences page.
  registerHrFontLicenses();
  // Edge to edge, as native apps draw; each screen keeps clear of the bars.
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  // Read before the first frame, so the app opens in the chosen theme and
  // language; a preferences failure falls back to the system's.
  final store = SharedPreferencesAsync();
  String? theme;
  String? language;
  final kept = <String, String?>{};
  try {
    theme = await store.getString(themeKey);
    language = await store.getString(languageKey);
    for (final s in AccessSetting.values) {
      kept[s.key(prefsApp)] = await store.getString(s.key(prefsApp));
    }
  } on Object catch (e) {
    debugPrint('press: preferences unavailable: ${e.runtimeType}');
  }
  final prefs = Prefs.fromStored(
    theme: theme,
    language: language,
    access: AccessSettings.fromStored((k) => kept[k], prefsApp),
    write: (key, value) => value == null ? store.remove(key) : store.setString(key, value),
  );
  // The look while the app is closed, scheduled where the member turned it on.
  await initBackgroundLook(backgroundLookDispatcher, looks: true, app: 'press', task: 'press.look');
  GlideBinding.appReducedMotion = () => prefs.access.reduceMotion;
  runApp(
    DeviceVaultRecoveryScope<Workspace>(
      boot: _boot,
      quarantine: () async => quarantineNativeVault(await deviceVaultPath('press.db')),
      builder: (boot, resetDeviceCopy) =>
          PressApp(boot: boot, prefs: prefs, resetDeviceCopy: kIsWeb ? null : resetDeviceCopy),
    ),
  );
}

/// Opens the encrypted copy of the desk. The 32-byte key is made once per
/// install and lives only in the platform's secure store; losing it means a
/// fresh sync, never lost desk data.
Future<Workspace> _boot() async {
  await RustLibPress.init();
  if (_supabaseUrl.isEmpty || _anonKey.isEmpty) throw const NotConfigured();
  final PressCore core;
  if (kIsWeb) {
    // The browser keeps the copy and its key its own way (ADR-0008).
    core = await openWebCore(supabaseUrl: _supabaseUrl, anonKey: _anonKey);
  } else {
    const storage = FlutterSecureStorage();
    var hex = await storage.read(key: _keyName);
    if (hex == null || hex.length != 64) {
      final rng = Random.secure();
      hex = List.generate(32, (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
      await storage.write(key: _keyName, value: hex);
    }
    final key = Uint8List.fromList(
      List.generate(32, (i) => int.parse(hex!.substring(i * 2, i * 2 + 2), radix: 16)),
    );
    final dir = await getApplicationSupportDirectory();
    core = await PressCore.openPress(
      dbPath: '${dir.path}/press.db',
      key: key,
      supabaseUrl: _supabaseUrl,
      anonKey: _anonKey,
    );
  }
  final workspace = Workspace(BridgeCore(core));
  await workspace.load();
  return workspace;
}
