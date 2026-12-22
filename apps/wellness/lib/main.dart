import 'dart:async';

import 'app_lock.dart';

import 'package:dutiva_notice/background.dart' show initBackgroundLook;

import 'background_sync.dart';
import 'bubble_view.dart';

import 'package:dutiva_device_ai/dutiva_device_ai.dart' show PlatformDeviceAi, embeddingModels;
import 'package:dutiva_vault/dutiva_vault.dart';
import 'package:dutiva_web/browser_bar.dart';
import 'package:dutiva_web/web_vault.dart'
    show VaultRecoveryButton, VaultSaveWarning, WebVaultOpenFailure, WebVaultUnsupportedFailure;

import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_carry/dutiva_carry.dart';
import 'package:dutiva_design/frame.dart' show FocusRingLayer, keepSemanticsOn;
import 'package:dutiva_design/places.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_design/wheel_glide.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'adaptive.dart';
import 'atmosphere.dart';
import 'core_port.dart';
import 'failures.dart';
import 'home_shell.dart';
import 'mira_bubble.dart';
import 'native_push.dart';
import 'own_server.dart';
import 'page_address.dart';
import 'restart.dart';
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
  // Each page its own address under /app, and the page's text readable by
  // the browser from the first frame (the desktop audit, 2026-11-30).
  useAppPathUrls();
  keepSemanticsOn();
  registerWellnessFontLicenses();
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  // Text shared into the app waits here until the signed-in app shows it.
  unawaited(CarryInbox.instance.start());
  final store = SharedPreferencesAsync();
  String? theme;
  String? language;
  String? lock;
  String? letter;
  String? voiceReplies;
  String? lowStimulation;
  String? reduceMotion;
  String? largerText;
  String? readingType;
  String? hideCounts;
  String? focusMode;
  String? highContrast;
  String? shareCheckinsRow;
  String? serverUrl;
  String? serverKey;
  String? pendingCode;
  try {
    theme = await store.getString(themeKey);
    language = await store.getString(languageKey);
    lock = await store.getString(lockKey);
    letter = await store.getString(letterKey);
    voiceReplies = await store.getString(voiceRepliesKey);
    lowStimulation = await store.getString(lowStimulationKey);
    reduceMotion = await store.getString(reduceMotionKey);
    largerText = await store.getString(largerTextKey);
    readingType = await store.getString(readingTypeKey);
    hideCounts = await store.getString(hideCountsKey);
    focusMode = await store.getString(focusModeKey);
    highContrast = await store.getString(highContrastKey);
    shareCheckinsRow = await store.getString(shareCheckinsRowKey);
    serverUrl = await store.getString(serverUrlKey);
    serverKey = await store.getString(serverKeyKey);
    pendingCode = await store.getString(pendingCodeKey);
  } on Object catch (e) {
    debugPrint('wellness: preferences unavailable: ${e.runtimeType}');
  }
  final prefs = Prefs.fromStored(
    theme: theme,
    language: language,
    lock: lock == 'on',
    letter: letter == 'on',
    voiceReplies: voiceReplies == 'on',
    lowStimulation: lowStimulation == 'on',
    reduceMotion: reduceMotion == 'on',
    largerText: largerText == 'on',
    readingType: readingType == 'on',
    hideCounts: hideCounts == 'on',
    focusMode: focusMode == 'on',
    highContrast: highContrast == 'on',
    shareCheckinsRow: shareCheckinsRow == 'on',
    serverUrl: serverUrl,
    serverKey: serverKey,
    pendingCode: pendingCode,
    write: (key, value) => value == null ? store.remove(key) : store.setString(key, value),
  );
  // The look while the app is closed, scheduled where the member turned it on.
  await initBackgroundLook(backgroundSyncDispatcher);
  Future<void> quarantineDeviceCopy() async {
    final server = serverFor(
      savedUrl: prefs.ownServer?.url,
      savedKey: prefs.ownServer?.key,
      defaultUrl: _supabaseUrl,
      defaultKey: _anonKey,
    );
    await quarantineNativeVault(await deviceVaultPath(vaultFileName(server.own)));
  }

  // Switching servers (ADR-0012) opens the app again from a new boot. The
  // vault on the old server is closed first: nothing of it (a held turn's
  // retry, a sync, Mira's timers) runs on against the server left behind.
  Future<Vault>? current;
  GlideBinding.appReducedMotion = () => prefs.access.reduceMotion;
  runApp(
    RestartHost(
      beforeRestart: () async => (await current)?.close(),
      builder: () => WellnessApp(
        boot: current = _boot(prefs),
        prefs: prefs,
        address: kIsWeb ? Uri.base : null,
        quarantineDeviceCopy: kIsWeb ? null : quarantineDeviceCopy,
      ),
    ),
  );
}

/// The bridge is loaded (`RustLib.init` runs once per process).
bool _rustReady = false;

/// Loads Blink into the core when its verified shared-store files are
/// already on this device. Nothing is downloaded here: downloads stay on
/// the person's say (ADR-0030); before that, memory retrieval keeps its
/// documented newest-first fallback.
void _installMemoryEmbeddings() {
  if (memoryEmbeddingModelReady()) return;
  unawaited(
    () async {
      final bytes = await embeddingModels().bytes();
      if (bytes == null || memoryEmbeddingModelReady()) return;
      await installMemoryEmbeddingModel(
        tokenizerBytes: bytes.tokenizer,
        modelBytes: bytes.weights,
        configBytes: bytes.config,
      );
    }().catchError(
      (Object e) => debugPrint('wellness: memory embeddings unavailable: ${e.runtimeType}'),
    ),
  );
}

/// Opens the encrypted vault. The 32-byte key is made once per install and
/// lives only in the platform's secure store; losing it means a fresh
/// sync, never lost account data.
Future<Vault> _boot(Prefs prefs) async {
  // The core starts here, after the first frame: the opening screen shows
  // at once instead of waiting on it.
  // Once per process: a second boot (another server, ADR-0012) reuses it.
  if (!_rustReady) {
    await RustLibWellness.init();
    _rustReady = true;
  }
  final vault = await _open(prefs.ownServer);
  _installMemoryEmbeddings();
  markVaultReady();
  return vault;
}

/// Opens the core against Dutiva's server, or the member's own when they
/// chose one ([own], ADR-0012): each server has its own vault, so the two
/// never mix.
Future<Vault> _open(OwnServer? own) async {
  if (_preview) {
    final core = RustCore(await WellnessCore.wellnessPreview());
    final vault = Vault(
      core,
      preview: true,
      device: const PlatformDeviceAi(),
      nativePush: NativePushRegistration(core: core),
    );
    await vault.load();
    return vault;
  }
  final server = serverFor(
    savedUrl: own?.url,
    savedKey: own?.key,
    defaultUrl: _supabaseUrl,
    defaultKey: _anonKey,
  );
  if (server.url.isEmpty || server.key.isEmpty) throw const _NotConfigured();
  if (kIsWeb) {
    // The browser keeps the vault and its key its own way (ADR-0008).
    final core = await openWebCore(
      supabaseUrl: server.url,
      anonKey: server.key,
      vaultName: webVaultName(server.own),
    );
    final port = RustCore(core);
    final vault = Vault(
      port,
      connectivity: Connectivity().onConnectivityChanged,
      device: const PlatformDeviceAi(),
      nativePush: NativePushRegistration(
        core: port,
        storageKey: '${NativePushRegistration.tokenKey}.${serverTag(server.url)}',
      ),
    );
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
  final core = await WellnessCore.openWellness(
    dbPath: '${dir.path}/${vaultFileName(server.own)}',
    key: key,
    supabaseUrl: server.url,
    anonKey: server.key,
  );
  // The held crisis turn goes the moment the network returns
  // (ADR-0005, decision 3) — connectivity_plus is the platform's word
  // for that return.
  final port = RustCore(core);
  final vault = Vault(
    port,
    connectivity: Connectivity().onConnectivityChanged,
    device: const PlatformDeviceAi(),
    nativePush: NativePushRegistration(
      core: port,
      storageKey: '${NativePushRegistration.tokenKey}.${serverTag(server.url)}',
    ),
  );
  await vault.load();
  return vault;
}

class _NotConfigured implements Exception {
  const _NotConfigured();
}

class WellnessApp extends StatefulWidget {
  const WellnessApp({
    super.key,
    required this.boot,
    required this.prefs,
    this.now,
    this.unlock = deviceUnlock,
    this.address,
    this.places,
    this.quarantineDeviceCopy,
  });

  /// Where the member is, in the browser's address bar and tab title; a
  /// test may hand in its own.
  final Places? places;
  final Future<Vault> boot;
  final Prefs prefs;

  /// The web app's own address, read once for a connect link
  /// (`?server=…&key=…`, ADR-0012); null on a device.
  final Uri? address;

  /// How the app lock asks the device (a fake in tests).
  final Unlocker unlock;

  /// Moves this device's unreadable encrypted copy aside, without deleting
  /// it. Null in the browser and in tests outside native recovery.
  final Future<void> Function()? quarantineDeviceCopy;

  /// The clock, for tests.
  final DateTime Function()? now;

  @override
  State<WellnessApp> createState() => _WellnessAppState();
}

class _WellnessAppState extends State<WellnessApp> {
  late final Places _places = widget.places ?? Places();
  late final _delegate = PlacesDelegate(places: _places, builder: _home);

  Prefs get prefs => widget.prefs;

  @override
  void dispose() {
    _delegate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PrefsScope(
      prefs: prefs,
      child: ListenableBuilder(
        listenable: prefs,
        builder: (context, _) {
          // The browser's bar follows a theme chosen in You, as the app does.
          if (kIsWeb) {
            paintBrowserBar(
              prefs.themeMode,
              light: WellnessTokens.light.floor,
              dark: WellnessTokens.dark.floor,
            );
          }
          return _app();
        },
      ),
    );
  }

  Widget _app() {
    return MaterialApp.router(
      onGenerateTitle: (c) {
        _places.fallbackTitle = c.t(WellnessCommon.appName);
        return _places.title;
      },
      debugShowCheckedModeBanner: false,
      theme: _theme(WellnessTokens.light, Brightness.light),
      darkTheme: _theme(WellnessTokens.dark, Brightness.dark),
      themeMode: prefs.themeMode,
      locale: prefs.locale,
      supportedLocales: supportedLocales,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) {
        // Sensory & access (S5; dutiva_access, every app's), applied at
        // the root so every screen reads them the same way: larger text
        // composes with the device's scale, and reduce motion joins the
        // OS setting — either one stills the app.
        return MediaQuery(
          data: applyAccess(MediaQuery.of(context), prefs.access),
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: systemBarsFor(Theme.of(context).brightness),
            // The lock wraps the root navigator: whatever is pushed over
            // the app (a sheet, a dialog, Pause, a call) is covered too.
            // On a computer the key in focus shows a ring.
            child: HighContrastTheme(
              child: FocusRingLayer(
                child: VaultSaveWarning(
                  child: _LockGate(
                    boot: widget.boot,
                    prefs: prefs,
                    unlock: widget.unlock,
                    child: child!,
                  ),
                ),
              ),
            ),
          ),
        );
      },
      localeResolutionCallback: (locale, supported) =>
          locale?.languageCode == 'fr' ? supported.last : supported.first,
      routerDelegate: _delegate,
      routeInformationParser: const PlacesParser(),
    );
  }

  Widget _home(BuildContext context) => FutureBuilder<Vault>(
    future: widget.boot,
    builder: (context, snap) {
      if (snap.hasError) {
        // The failure's type and message only: never keys or memories.
        debugPrint('wellness: startup failed: ${snap.error.runtimeType}: ${snap.error}');
        return _BootError(error: snap.error!, quarantineDeviceCopy: widget.quarantineDeviceCopy);
      }
      if (!snap.hasData) return const _Opening();
      return _Root(vault: snap.data!, now: widget.now, address: widget.address, places: _places);
    },
  );

  ThemeData _theme(WellnessTokens t, Brightness brightness) {
    return accessTheme(wellnessTheme(t, brightness), prefs.access);
  }
}

/// Signed in → the shell; signed out → sign-in. Syncs when the app returns
/// to the foreground. The app lock sits above, over the root navigator
/// ([_LockGate]).
class _Root extends StatefulWidget {
  const _Root({required this.vault, required this.places, this.now, this.address});
  final Places places;
  final Vault vault;
  final DateTime Function()? now;
  final Uri? address;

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
    if (widget.address case final address?) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _offerConnectLink(address));
    }
  }

  /// A connect link opened as the app's address (ADR-0012): offered once,
  /// never applied without the member's yes, and dropped from the bar
  /// either way. Only an `https` server is offered.
  Future<void> _offerConnectLink(Uri address) async {
    final q = address.queryParameters;
    if (!q.containsKey('server')) return;
    clearPageQuery();
    if (!mounted) return;
    final server = connectQuery(q);
    if (server == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.t(WellnessMind.serverUrlBad))));
      return;
    }
    final prefs = PrefsScope.of(context);
    if (prefs.ownServer == server) return;
    final restart = AppRestart.maybeOf(context);
    final ok = await confirm(
      context,
      title: context.t(WellnessMind.connectTitle),
      body: context.tf(WellnessMind.connectBody, {'host': server.host}),
      confirmLabel: context.t(WellnessMind.connect),
      cancelLabel: context.t(WellnessMind.notNow),
    );
    if (!ok) return;
    Feel.commit();
    await prefs.setOwnServer(server);
    restart?.call();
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
    // In Mira's bubble window (Android 11+) the same app draws only her
    // conversation; the app's window draws the places as ever.
    final inBubble = BubbleScope.of(context).inBubble;
    return ListenableBuilder(
      listenable: Listenable.merge([widget.vault, inBubble]),
      builder: (context, _) => !widget.vault.signedIn
          ? SignInScreen(vault: widget.vault, prefs: PrefsScope.maybeOf(context))
          : inBubble.value
          ? MiraBubbleView(vault: widget.vault)
          : HomeShell(vault: widget.vault, now: widget.now, places: widget.places),
    );
  }
}

/// The app lock over the root navigator, once the vault says who is
/// signed in. The tree stays the same shape while the vault opens, so the
/// navigator under it is never rebuilt.
class _LockGate extends StatefulWidget {
  const _LockGate({
    required this.boot,
    required this.prefs,
    required this.unlock,
    required this.child,
  });
  final Future<Vault> boot;
  final Prefs prefs;
  final Unlocker unlock;
  final Widget child;

  @override
  State<_LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<_LockGate> {
  Vault? _vault;

  @override
  void initState() {
    super.initState();
    widget.boot.then((vault) {
      if (!mounted) return;
      vault.addListener(_changed);
      setState(() => _vault = vault);
    }, onError: (_) {});
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    _vault?.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vault = _vault;
    final prefs = widget.prefs;
    return AppLock(
      ready: vault != null,
      enabled: vault != null && prefs.lock && vault.signedIn,
      title: context.t(S.locked),
      unlockLabel: context.t(S.unlock),
      reason: context.t(S.unlockReason),
      unlock: widget.unlock,
      signOut: vault == null
          ? null
          : LockSignOut(
              label: context.t(WellnessCommon.signOut),
              body: context.t(S.signOutBody),
              cancelLabel: context.t(WellnessCommon.cancel),
              run: () async {
                await vault.signOut();
                await prefs.setLock(false);
              },
            ),
      child: widget.child,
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
  const _BootError({required this.error, this.quarantineDeviceCopy});
  final Object error;
  final Future<void> Function()? quarantineDeviceCopy;

  Future<void> _resetDeviceCopy(BuildContext context) async {
    await quarantineDeviceCopy!();
    if (!context.mounted) return;
    AppRestart.maybeOf(context)?.call();
  }

  String? get vaultName => switch (error) {
    WebVaultOpenFailure(:final vaultName) => vaultName,
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final msg = switch (error) {
      _NotConfigured() => S.errConfig,
      VaultOpenElsewhere() => S.errOpenElsewhere,
      WebVaultUnsupportedFailure() => FrameText.browserCopyUnsupported,
      WebVaultOpenFailure() => FrameText.browserCopyNotOpened,
      Failure(kind: FailureKind.storeLocked) when quarantineDeviceCopy != null =>
        FrameText.deviceCopyNotOpened,
      Failure f => failureMessage(f),
      _ => S.errStore,
    };
    return Atmosphere(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(WellnessSpace.xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(context.t(msg), textAlign: TextAlign.center),
                if (vaultName != null &&
                    error is! _NotConfigured &&
                    error is! VaultOpenElsewhere) ...[
                  const SizedBox(height: WellnessSpace.xl),
                  VaultRecoveryButton(vaultName: vaultName!),
                ],
                if (error case Failure(kind: FailureKind.storeLocked)
                    when quarantineDeviceCopy != null) ...[
                  const SizedBox(height: WellnessSpace.xl),
                  DeviceVaultRecoveryButton(reset: () => _resetDeviceCopy(context)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
