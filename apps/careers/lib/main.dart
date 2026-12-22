import 'package:dutiva_design/frame.dart' show keepSemanticsOn;
import 'package:dutiva_design/places.dart' show useAppPathUrls;

import 'dart:async';
import 'dart:math';

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_design/wheel_glide.dart';
import 'package:dutiva_bridge/careers.dart';
import 'package:dutiva_design/wellness.dart' show registerWellnessFontLicenses;
import 'package:dutiva_vault/dutiva_vault.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dutiva_notice/background.dart' show initBackgroundLook;

import 'app.dart';
import 'incoming_links.dart';
import 'background_look.dart';
import 'core_port.dart';
import 'sign_in_link.dart';
import 'web_core.dart';
import 'workspace.dart';

/// HR's Supabase project (Careers is HR's candidate side, ADR-0026), from
/// the build, never from source:
/// `flutter run --dart-define=SUPABASE_URL=… --dart-define=SUPABASE_ANON_KEY=…`.
/// Never another product's (ADR-0002); its own vault and key, never the
/// HR app's.
const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

/// Its own key, under its own name: the products share no keychain entry.
const _keyName = 'dutiva.careers.db_key.v1';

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
  String? pendingCode;
  final kept = <String, String?>{};
  try {
    theme = await store.getString(themeKey);
    language = await store.getString(languageKey);
    pendingCode = await store.getString(pendingCodeKey);
    for (final s in AccessSetting.values) {
      kept[s.key(prefsApp)] = await store.getString(s.key(prefsApp));
    }
  } on Object catch (e) {
    debugPrint('careers: preferences unavailable: ${e.runtimeType}');
  }
  final prefs = Prefs.fromStored(
    theme: theme,
    language: language,
    pendingCode: pendingCode,
    access: AccessSettings.fromStored((k) => kept[k], prefsApp),
    write: (key, value) => value == null ? store.remove(key) : store.setString(key, value),
  );
  // The look while the app is closed, scheduled where the member turned it on.
  await initBackgroundLook(backgroundLookDispatcher);
  GlideBinding.appReducedMotion = () => prefs.access.reduceMotion;
  final links = deviceLinks();
  runApp(
    DeviceVaultRecoveryScope<Workspace>(
      boot: _boot,
      quarantine: () async => quarantineNativeVault(await deviceVaultPath('careers.db')),
      builder: (boot, resetDeviceCopy) => CareersApp(
        boot: boot,
        prefs: prefs,
        links: links,
        resetDeviceCopy: kIsWeb ? null : resetDeviceCopy,
      ),
    ),
  );
}

/// Opens the encrypted copy of the candidate's records. The 32-byte key is
/// made once per install and lives only in the platform's secure store;
/// losing it means a fresh sync, never lost data.
Future<Workspace> _boot() async {
  // Read synchronously: Flutter's path URLs can consume the fragment while
  // the first awaited bridge initialization is still in flight.
  final emailedLink = kIsWeb ? signInLink() : null;
  await RustLibCareers.init();
  registerWellnessFontLicenses(); // Lora
  if (_supabaseUrl.isEmpty || _anonKey.isEmpty) throw const NotConfigured();
  final CareersCore core;
  if (kIsWeb) {
    // The browser keeps the copy and its key its own way (ADR-0008).
    core = await openWebCore(
      supabaseUrl: _supabaseUrl,
      anonKey: _anonKey,
      takeOver: emailedLink != null,
    );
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
    core = await CareersCore.openCareers(
      dbPath: '${dir.path}/careers.db',
      key: key,
      supabaseUrl: _supabaseUrl,
      anonKey: _anonKey,
    );
  }
  final workspace = Workspace(BridgeCore(core))
    // A posting's Apply on the web board lands here (ADR-0026, decision 6).
    ..link = kIsWeb ? portalLink(Uri.base) : null;
  if (emailedLink != null) {
    // A signed-in browser already has its account; an emailed link belongs
    // to signing in, never to silently replacing that account.
    if (await core.signedInEmail() == null) {
      try {
        await workspace.acceptLink(emailedLink);
      } on Failure catch (f) {
        workspace.linkFailure = f;
      } on Object catch (e) {
        debugPrint('careers: sign-in link not accepted: ${e.runtimeType}');
      }
    }
    dropSignInLink();
  }
  await workspace.load();
  return workspace;
}
