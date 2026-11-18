import 'dart:async';

import 'app_lock.dart';
import 'background_sync.dart';

import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_carry/dutiva_carry.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_design/wheel_glide.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'atmosphere.dart';
import 'core_port.dart';
import 'failures.dart';
import 'home_shell.dart';
import 'settings.dart';
import 'sign_in.dart';
import 'strings.dart';
import 'perf_mark.dart';
import 'vault.dart';
import 'web_core.dart';

/// Wellness's own Supabase project, from the build, never from source:
/// `flutter run --dart-define=SUPABASE_URL=… --dart-define=SUPABASE_ANON_KEY=…`.
/// Never Invest's or Dutiva Web's (ADR-0002).
const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

/// Its own key, under its own name: the products share no keychain entry.
const _keyName = 'dutiva.wellness.db_key.v1';

/// `--dart-define=DUTIVA_PREVIEW=true` opens the core's Wellness preview:
/// sample memories in memory, no server, nothing synced. The build says
/// so on screen.
const _preview = bool.fromEnvironment('DUTIVA_PREVIEW');

Future<void> main() async {
  // In the browser a mouse wheel glides, as on the pages around the app.
  GlideBinding.ensureInitialized();
  registerWellnessFontLicenses();
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  // Text shared into the app waits here until the signed-in app shows it.
  unawaited(CarryInbox.instance.start());
  final store = SharedPreferencesAsync();
  String? theme;
  String? language;
  String? lock;
  String? background;
  String? letter;
  String? voiceReplies;
  try {
    theme = await store.getString(themeKey);
    language = await store.getString(languageKey);
    lock = await store.getString(lockKey);
    background = await store.getString(backgroundKey);
    letter = await store.getString(letterKey);
    voiceReplies = await store.getString(voiceRepliesKey);
  } on Object catch (e) {
    debugPrint('wellness: preferences unavailable: ${e.runtimeType}');
  }
  final prefs = Prefs.fromStored(
    theme: theme,
    language: language,
    lock: lock == 'on',
    background: background == 'on',
    letter: letter == 'on',
    voiceReplies: voiceReplies == 'on',
    write: (key, value) => value == null ? store.remove(key) : store.setString(key, value),
  );
  try {
    await initBackgroundSync();
  } on Object catch (e) {
    debugPrint('wellness: background sync unavailable: ${e.runtimeType}');
  }
  runApp(WellnessApp(boot: _boot(), prefs: prefs));
}

/// Opens the encrypted vault. The 32-byte key is made once per install and
/// lives only in the platform's secure store; losing it means a fresh
/// sync, never lost account data.
Future<Vault> _boot() async {
  // The core starts here, after the first frame: the opening screen shows
  // at once instead of waiting on it.
  await RustLib.init();
  final vault = await _open();
  markVaultReady();
  return vault;
}

Future<Vault> _open() async {
  if (_preview) {
    final vault = Vault(RustCore(await DutivaCore.wellnessPreview()), preview: true);
    await vault.load();
    return vault;
  }
  if (_supabaseUrl.isEmpty || _anonKey.isEmpty) throw const _NotConfigured();
  if (kIsWeb) {
    // The browser keeps the vault and its key its own way (ADR-0008).
    final core = await openWebCore(supabaseUrl: _supabaseUrl, anonKey: _anonKey);
    final vault = Vault(RustCore(core), connectivity: Connectivity().onConnectivityChanged);
    await vault.load();
    return vault;
  }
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
  final core = await DutivaCore.openWellness(
    dbPath: '${dir.path}/wellness.db',
    key: key,
    supabaseUrl: _supabaseUrl,
    anonKey: _anonKey,
  );
  // The held crisis turn goes the moment the network returns
  // (ADR-0005, decision 3) — connectivity_plus is the platform's word
  // for that return.
  final vault = Vault(RustCore(core), connectivity: Connectivity().onConnectivityChanged);
  await vault.load();
  return vault;
}

class _NotConfigured implements Exception {
  const _NotConfigured();
}

class WellnessApp extends StatelessWidget {
  const WellnessApp({
    super.key,
    required this.boot,
    required this.prefs,
    this.now,
    this.unlock = deviceUnlock,
  });
  final Future<Vault> boot;
  final Prefs prefs;

  /// How the app lock asks the device (a fake in tests).
  final Unlocker unlock;

  /// The clock, for tests.
  final DateTime Function()? now;

  @override
  Widget build(BuildContext context) {
    return PrefsScope(
      prefs: prefs,
      child: ListenableBuilder(listenable: prefs, builder: (context, _) => _app()),
    );
  }

  Widget _app() {
    return MaterialApp(
      onGenerateTitle: (c) => c.t(WellnessCommon.appName),
      debugShowCheckedModeBanner: false,
      theme: wellnessTheme(WellnessTokens.light, Brightness.light),
      darkTheme: wellnessTheme(WellnessTokens.dark, Brightness.dark),
      themeMode: prefs.themeMode,
      locale: prefs.locale,
      supportedLocales: supportedLocales,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: systemBarsFor(Theme.of(context).brightness),
        child: child!,
      ),
      localeResolutionCallback: (locale, supported) =>
          locale?.languageCode == 'fr' ? supported.last : supported.first,
      home: FutureBuilder<Vault>(
        future: boot,
        builder: (context, snap) {
          if (snap.hasError) {
            // The failure's type and message only: never keys or memories.
            debugPrint('wellness: startup failed: ${snap.error.runtimeType}: ${snap.error}');
            return _BootError(error: snap.error!);
          }
          if (!snap.hasData) return const _Opening();
          return _Root(vault: snap.data!, now: now, unlock: unlock);
        },
      ),
    );
  }
}

/// Signed in → the shell; signed out → sign-in. Syncs when the app returns
/// to the foreground.
class _Root extends StatefulWidget {
  const _Root({required this.vault, this.now, required this.unlock});
  final Vault vault;
  final DateTime Function()? now;
  final Unlocker unlock;

  @override
  State<_Root> createState() => _RootState();
}

class _RootState extends State<_Root> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onPause: widget.vault.speech.appPaused,
      onResume: () {
        widget.vault.speech.appResumed();
        widget.vault.speech.retryMissing();
        unawaited(widget.vault.sync());
      },
    );
    // While the app is open it also syncs every 15 minutes; on start, after
    // a change and on return it already does.
    _every = Timer.periodic(syncEvery, (_) => unawaited(widget.vault.sync()));
  }

  /// How often an open app syncs on its own.
  static const syncEvery = Duration(minutes: 15);
  late final Timer _every;

  @override
  void dispose() {
    _lifecycle.dispose();
    _every.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.vault,
      builder: (context, _) {
        final prefs = PrefsScope.of(context);
        return AppLock(
          enabled: prefs.lock && widget.vault.signedIn,
          title: context.t(S.locked),
          unlockLabel: context.t(S.unlock),
          reason: context.t(S.unlockReason),
          unlock: widget.unlock,
          child: widget.vault.signedIn
              ? HomeShell(vault: widget.vault, now: widget.now)
              : SignInScreen(vault: widget.vault),
        );
      },
    );
  }
}

/// The web's "Opening your space…", shown only if opening takes a while
/// (the key store waiting for the device to unlock).
class _Opening extends StatefulWidget {
  const _Opening();

  @override
  State<_Opening> createState() => _OpeningState();
}

class _OpeningState extends State<_Opening> {
  bool _slow = false;
  late final Timer _timer = Timer(const Duration(seconds: 2), () => setState(() => _slow = true));

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Atmosphere(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Center(
          child: _slow
              ? Padding(
                  padding: const EdgeInsets.all(WellnessSpace.xl),
                  child: Text(context.t(WellnessCommon.opening), textAlign: TextAlign.center),
                )
              : const SizedBox.shrink(),
        ),
      ),
    );
  }
}

class _BootError extends StatelessWidget {
  const _BootError({required this.error});
  final Object error;

  @override
  Widget build(BuildContext context) {
    final msg = switch (error) {
      _NotConfigured() => S.errConfig,
      Failure f => failureMessage(f),
      _ => S.errStore,
    };
    return Atmosphere(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(WellnessSpace.xl),
            child: Text(context.t(msg), textAlign: TextAlign.center),
          ),
        ),
      ),
    );
  }
}
