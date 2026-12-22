import 'dart:async';

import 'app_lock.dart';
import 'passkey_vault.dart';

import 'package:dutiva_notice/background.dart' show initBackgroundLook;

import 'background_sync.dart';

import 'dart:math';

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_bridge/invest.dart';
import 'package:dutiva_device_ai/dutiva_device_ai.dart'
    show PlatformDeviceAi, embeddingModels, setGemmaMirror;
import 'package:dutiva_carry/dutiva_carry.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_design/frame.dart' show FocusRingLayer, keepSemanticsOn;
import 'package:dutiva_design/places.dart';
import 'package:dutiva_design/wheel_glide.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_vault/dutiva_vault.dart';
import 'package:dutiva_web/browser_bar.dart';
import 'package:dutiva_web/web_vault.dart'
    show
        VaultOpenElsewhere,
        VaultRecoveryButton,
        VaultSaveWarning,
        WebVaultOpenFailure,
        WebVaultUnsupportedFailure,
        resetWebVault,
        takeOverVault;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'book.dart';
import 'core_port.dart';
import 'failures.dart';
import 'home_shell.dart';
import 'incoming_links.dart';
import 'settings.dart';
import 'sign_in.dart';
import 'sign_in_link.dart';
import 'strings.dart';
import 'web_core.dart';

/// Supabase project settings come from the build, never from source:
/// `flutter run --dart-define=SUPABASE_URL=… --dart-define=SUPABASE_ANON_KEY=…`
const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

const _keyName = 'dutiva.invest.db_key.v1';

/// `--dart-define=DUTIVA_PREVIEW=true` opens the core's preview book: sample
/// accounts in memory, no server, nothing synced. For demos and device
/// checks; the build says so on screen.
const _preview = bool.fromEnvironment('DUTIVA_PREVIEW');

/// Fixed local time for browser-engine evidence in a deliberate debug preview
/// build (`--dart-define=DUTIVA_PREVIEW_NOW=2027-01-15T12:00:00`). It is empty
/// in normal demos and every production-shaped build; the preview-only branch
/// below is the only reader.
const _previewNow = String.fromEnvironment('DUTIVA_PREVIEW_NOW');

/// An address that serves Gemma's files instead of Hugging Face
/// (ADR-0015); empty: Hugging Face.
const _gemmaMirror = String.fromEnvironment('GEMMA_MIRROR');

Future<void> main() async {
  // An emailed sign-in link's fragment is read before anything else: once
  // the app starts, its router rewrites the address and the tokens are gone.
  final link = signInLink();
  // In the browser a mouse wheel glides, as on the pages around the app.
  GlideBinding.ensureInitialized();
  // Each page its own address under /app, and the page's text readable by
  // the browser from the first frame (the desktop audit, 2026-11-30). After
  // the binding: semantics are the binding's.
  useAppPathUrls();
  keepSemanticsOn();
  // Edge to edge, as native apps draw: the app paints behind the status and
  // navigation bars, and each screen keeps its content clear of them.
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  await RustLibInvest.init();
  // Text shared into the app waits here until the signed-in app shows it.
  unawaited(CarryInbox.instance.start());
  // Read before the first frame, so the app opens in the chosen theme and
  // language. A preferences failure falls back to the system's.
  final store = SharedPreferencesAsync();
  String? theme;
  String? language;
  String? lock;
  String? checkupsCompact;
  String? holdingsDensity;
  String? holdingPerformance;
  String? holdingAllocation;
  String? holdingGuidance;
  final kept = <String, String?>{};
  try {
    theme = await store.getString(themeKey);
    language = await store.getString(languageKey);
    lock = await store.getString(lockKey);
    checkupsCompact = await store.getString(checkupsCompactKey);
    holdingsDensity = await store.getString(holdingsDensityKey);
    holdingPerformance = await store.getString(holdingPerformanceKey);
    holdingAllocation = await store.getString(holdingAllocationKey);
    holdingGuidance = await store.getString(holdingGuidanceKey);
    for (final setting in AccessSetting.values) {
      final key = setting.key('invest');
      kept[key] = await store.getString(key);
    }
  } on Object catch (e) {
    debugPrint('invest: preferences unavailable: ${e.runtimeType}');
  }
  if (passkeyVaultPreview) configurePasskeyVault();
  final sealed = kIsWeb && !_preview && await browserVaultIsSealed();
  final prefs = Prefs.fromStored(
    theme: theme,
    language: language,
    lock: lock == 'on' || sealed,
    checkupsCompact: checkupsCompact == 'on',
    holdingsDensity: holdingsDensity,
    holdingPerformance: holdingPerformance != 'off',
    holdingAllocation: holdingAllocation != 'off',
    holdingGuidance: holdingGuidance != 'off',
    access: AccessSettings.fromStored((key) => kept[key], 'invest'),
    write: (key, value) => value == null ? store.remove(key) : store.setString(key, value),
  );
  // The look while the app is closed, scheduled where the member turned it on.
  await initBackgroundLook(backgroundSyncDispatcher);
  setGemmaMirror(_gemmaMirror.isEmpty ? null : _gemmaMirror);
  final protectedBrowserVault = sealed || passkeyVaultPreview;
  Future<Book> boot() => _boot(link, preserveDeviceCopy: protectedBrowserVault).then((book) {
    _installMemoryEmbeddings();
    return book;
  });
  Future<void> reset({bool requireClosed = false}) => resetWebVault(
    webVaultName,
    requireClosed: requireClosed,
    beforeReload: () => prefs.setLock(false),
  );
  final bootReady = protectedBrowserVault && prefs.lock ? Completer<void>() : null;
  Future<Book> startBoot() => bootReady == null ? boot() : bootReady.future.then((_) => boot());
  GlideBinding.appReducedMotion = () => prefs.access.reduceMotion;
  final links = deviceLinks();
  runApp(
    DeviceVaultRecoveryScope<Book>(
      boot: startBoot,
      quarantine: () async => quarantineNativeVault(await deviceVaultPath('invest.db')),
      builder: (boot, resetNativeDeviceCopy) => InvestApp(
        boot: boot,
        prefs: prefs,
        links: links,
        unlock: protectedBrowserVault ? (_) => unlockWithVaultPasskey() : deviceUnlock,
        unlockBeforeBoot: bootReady == null
            ? null
            : () async {
                if (!await unlockWithVaultPasskey(opening: true)) return false;
                bootReady.complete();
                return true;
              },
        resetDeviceCopy: bootReady == null ? null : reset,
        resetLockedDeviceCopy: bootReady == null ? null : () => reset(requireClosed: true),
        resetNativeDeviceCopy: kIsWeb ? null : resetNativeDeviceCopy,
      ),
    ),
  );
}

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
      (Object e) => debugPrint('invest: memory embeddings unavailable: ${e.runtimeType}'),
    ),
  );
}

/// Opens the encrypted book. The 32-byte key is created once per install
/// and lives only in the platform's secure store (Keychain, Keystore,
/// libsecret); losing it means a fresh sync, never lost server data.
Future<Book> _boot(String? link, {required bool preserveDeviceCopy}) async {
  if (_preview) {
    final fixedNow = _previewNow.isEmpty ? null : DateTime.parse(_previewNow);
    final book = Book(
      RustCore(await InvestCore.preview()),
      preview: true,
      clock: fixedNow == null ? null : () => fixedNow,
      deviceAi: const PlatformDeviceAi(),
    );
    await book.load();
    return book;
  }
  if (_supabaseUrl.isEmpty || _anonKey.isEmpty) throw const _NotConfigured();
  if (kIsWeb) {
    // The browser keeps the book and its key its own way (ADR-0008).
    // The link opens a new tab while the one that asked for it stays open
    // (a phone never closes it): this window takes the vault over.
    final book = Book(
      RustCore(
        await openWebCore(
          supabaseUrl: _supabaseUrl,
          anonKey: _anonKey,
          takeOver: link != null,
          preserveDeviceCopy: preserveDeviceCopy,
        ),
      ),
      deviceAi: const PlatformDeviceAi(),
    );
    // An emailed sign-in link opens this build with the session in the
    // address; the core turns it into a session, then it leaves the
    // address. A link that was used or ran out opens the sign-in screen
    // saying so, ready to send a new one.
    if (link != null) {
      try {
        await book.acceptLink(link);
      } on Failure catch (f) {
        book.linkFailure = f;
      } on Object catch (e) {
        debugPrint('invest: sign-in link not accepted: ${e.runtimeType}');
      }
      dropSignInLink();
    }
    await book.load();
    return book;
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
  final core = await InvestCore.openInvest(
    dbPath: '${dir.path}/invest.db',
    key: key,
    supabaseUrl: _supabaseUrl,
    anonKey: _anonKey,
  );
  final book = Book(RustCore(core), deviceAi: const PlatformDeviceAi());
  await book.load();
  return book;
}

class _NotConfigured implements Exception {
  const _NotConfigured();
}

class InvestApp extends StatefulWidget {
  const InvestApp({
    super.key,
    required this.boot,
    required this.prefs,
    this.unlock = deviceUnlock,
    this.links,
    this.places,
    this.resetDeviceCopy,
    this.resetLockedDeviceCopy,
    this.resetNativeDeviceCopy,
    this.unlockBeforeBoot,
  });

  /// Where the holder is, in the browser's address bar and tab title; a
  /// test may hand in its own.
  final Places? places;

  /// Links the system opens the app with (the emailed sign-in link on a
  /// phone or tablet); null in the browser, which reads its own address.
  final Stream<String>? links;

  /// How the app lock asks the device (a fake in tests).
  final Unlocker unlock;

  /// Confirmed recovery for a browser vault that cannot open (a fake in tests).
  final Future<void> Function()? resetDeviceCopy;

  /// Recovery before boot, while another tab may still own the vault.
  final Future<void> Function()? resetLockedDeviceCopy;

  /// Complete confirmed recovery for this device's unreadable encrypted copy.
  /// Null in the browser and in tests that do not exercise native recovery.
  final Future<void> Function()? resetNativeDeviceCopy;

  /// The browser vault needs a passkey before its core can open.
  final Future<bool> Function()? unlockBeforeBoot;
  final Future<Book> boot;
  final Prefs prefs;

  @override
  State<InvestApp> createState() => _InvestAppState();
}

class _InvestAppState extends State<InvestApp> {
  late final Places _places = widget.places ?? Places();
  late final _delegate = PlacesDelegate(places: _places, builder: _home);
  late bool _vaultLocked = widget.unlockBeforeBoot != null;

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
          // The browser's bar follows a theme chosen in Your plan, as the app does.
          if (kIsWeb) {
            paintBrowserBar(
              prefs.themeMode,
              light: DutivaTokens.light.floor,
              dark: DutivaTokens.dark.floor,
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
        _places.fallbackTitle = c.t(S.appName);
        return _places.title;
      },
      debugShowCheckedModeBanner: false,
      theme: _theme(DutivaTokens.light, Brightness.light),
      darkTheme: _theme(DutivaTokens.dark, Brightness.dark),
      themeMode: prefs.themeMode,
      locale: prefs.locale,
      supportedLocales: supportedLocales,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      // The system bars' icons follow the theme, light on dark, dark on light.
      builder: (context, child) => MediaQuery(
        data: applyAccess(MediaQuery.of(context), prefs.access),
        child: AccessScope(
          settings: prefs.access,
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: systemBarsFor(Theme.of(context).brightness),
            // On a computer the key in focus shows a ring.
            child: HighContrastTheme(
              child: FocusRingLayer(child: VaultSaveWarning(child: child!)),
            ),
          ),
        ),
      ),
      localeResolutionCallback: (locale, supported) =>
          locale?.languageCode == 'fr' ? supported.last : supported.first,
      routerDelegate: _delegate,
      routeInformationParser: const PlacesParser(),
    );
  }

  Widget _home(BuildContext context) {
    if (_vaultLocked) {
      return _VaultUnlock(
        unlock: () async {
          if (await widget.unlockBeforeBoot!() && mounted) {
            setState(() => _vaultLocked = false);
          }
        },
        resetDeviceCopy: widget.resetLockedDeviceCopy,
      );
    }
    return FutureBuilder<Book>(
      future: widget.boot,
      builder: (context, snap) {
        if (snap.hasError) {
          // The failure's type and message only: never keys or book data.
          debugPrint('invest: startup failed: ${snap.error.runtimeType}: ${snap.error}');
          final recoveryVault = switch (snap.error) {
            WebVaultOpenFailure(:final vaultName) => vaultName,
            _ => null,
          };
          final recovery = switch (snap.error) {
            WebVaultOpenFailure(:final vaultName) =>
              widget.resetDeviceCopy ?? () => resetWebVault(vaultName),
            _ => null,
          };
          final nativeRecovery = switch (snap.error) {
            Failure(kind: FailureKind.storeLocked) => widget.resetNativeDeviceCopy,
            _ => null,
          };
          return _BootError(
            error: snap.error!,
            resetDeviceCopy: recovery,
            resetNativeDeviceCopy: nativeRecovery,
            vaultName: recovery == null ? null : recoveryVault ?? webVaultName,
          );
        }
        if (!snap.hasData) return const _Opening();
        return _Root(
          book: snap.data!,
          unlock: widget.unlock,
          initiallyUnlocked: widget.unlockBeforeBoot != null,
          links: widget.links,
          places: _places,
        );
      },
    );
  }
}

extension on _InvestAppState {
  /// Invest's look, with reading-friendly type when it is on, and quieter
  /// under low stimulation: no ripple on a tap, no shadow under anything.
  ThemeData _theme(DutivaTokens tokens, Brightness brightness) {
    final base = accessTheme(dutivaTheme(tokens, brightness), prefs.access);
    if (!prefs.access.lowStimulation) return base;
    return base.copyWith(
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      shadowColor: Colors.transparent,
    );
  }
}

/// Signed in → ledger; signed out → sign-in. Syncs when the app returns
/// to the foreground. An emailed sign-in link that opens the app, at start
/// or while it runs, goes to the core.
class _Root extends StatefulWidget {
  const _Root({
    required this.book,
    required this.unlock,
    required this.initiallyUnlocked,
    required this.places,
    this.links,
  });
  final Places places;
  final Unlocker unlock;
  final bool initiallyUnlocked;
  final Book book;
  final Stream<String>? links;

  @override
  State<_Root> createState() => _RootState();
}

class _RootState extends State<_Root> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(widget.book.sync()));
    // While the app is open it also syncs every 15 minutes; on start, after
    // a change and on return it already does.
    _every = Timer.periodic(syncEvery, (_) => unawaited(widget.book.sync()));
    _links = widget.links?.where(isSignInLink).listen((url) => unawaited(_accept(url)));
  }

  StreamSubscription<String>? _links;

  /// A link that opens a signed-in app is left alone: the person is in
  /// already, and a link for another email must not swap the book's
  /// account. Signed out, the core checks it; a refusal (used, ran out,
  /// not a link) reopens the sign-in screen saying so.
  Future<void> _accept(String url) async {
    if (widget.book.signedIn) return;
    try {
      await widget.book.acceptIncomingLink(url);
    } on Object catch (e) {
      debugPrint('invest: sign-in link not accepted: ${e.runtimeType}');
    }
  }

  /// How often an open app syncs on its own.
  static const syncEvery = Duration(minutes: 15);
  late final Timer _every;

  @override
  void dispose() {
    _lifecycle.dispose();
    _every.cancel();
    unawaited(_links?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.book,
      builder: (context, _) {
        final prefs = PrefsScope.of(context);
        return AppLock(
          enabled: prefs.lock && widget.book.signedIn,
          initiallyUnlocked: widget.initiallyUnlocked,
          title: context.t(S.locked),
          unlockLabel: context.t(S.unlock),
          reason: context.t(S.unlockReason),
          unlock: widget.unlock,
          child: widget.book.signedIn
              ? HomeShell(book: widget.book, places: widget.places)
              // Keyed by refusals, so a refused link reaches a screen already showing.
              : SignInScreen(key: ValueKey(widget.book.linkRefusals), book: widget.book),
        );
      },
    );
  }
}

class _VaultUnlock extends StatefulWidget {
  const _VaultUnlock({required this.unlock, this.resetDeviceCopy});

  final Future<void> Function() unlock;
  final Future<void> Function()? resetDeviceCopy;

  @override
  State<_VaultUnlock> createState() => _VaultUnlockState();
}

class _VaultUnlockState extends State<_VaultUnlock> {
  bool _asking = false;

  Future<void> _ask() async {
    if (_asking) return;
    setState(() => _asking = true);
    try {
      await widget.unlock();
    } finally {
      if (mounted) setState(() => _asking = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(Space.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(context.t(S.locked), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: Space.lg),
            FilledButton(
              key: const ValueKey('unlock-vault'),
              onPressed: _asking ? null : _ask,
              child: Text(context.t(S.unlock)),
            ),
            if (!_asking && widget.resetDeviceCopy != null)
              VaultRecoveryButton(
                vaultName: webVaultName,
                primary: false,
                reset: (_) => widget.resetDeviceCopy!(),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Blank for the usual few milliseconds; if opening takes longer (the
/// platform key store waiting for the person to unlock it), says so.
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
    return Scaffold(
      body: Center(
        child: _slow
            ? Padding(
                padding: const EdgeInsets.all(Space.xl),
                child: Text(context.t(S.opening), textAlign: TextAlign.center),
              )
            : const SizedBox.shrink(),
      ),
    );
  }
}

class _BootError extends StatelessWidget {
  const _BootError({
    required this.error,
    this.resetDeviceCopy,
    this.resetNativeDeviceCopy,
    this.vaultName,
  });
  final Object error;
  final Future<void> Function()? resetDeviceCopy;
  final Future<void> Function()? resetNativeDeviceCopy;
  final String? vaultName;

  @override
  Widget build(BuildContext context) {
    final msg = switch (error) {
      _NotConfigured() => S.errConfig,
      VaultOpenElsewhere() => S.errOpenElsewhere,
      WebVaultUnsupportedFailure() => FrameText.browserCopyUnsupported,
      WebVaultOpenFailure() => FrameText.browserCopyNotOpened,
      Failure(kind: FailureKind.storeLocked) when resetNativeDeviceCopy != null =>
        FrameText.deviceCopyNotOpened,
      Failure f => failureMessage(f),
      _ => S.errStore,
    };
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(Space.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(context.t(msg), textAlign: TextAlign.center),
              if (error is VaultOpenElsewhere) ...[
                const SizedBox(height: Space.lg),
                FilledButton(
                  key: const ValueKey('use-here'),
                  onPressed: () => takeOverVault(webVaultName),
                  child: Text(context.t(S.useHere)),
                ),
              ],
              if (resetDeviceCopy != null &&
                  vaultName != null &&
                  error is! _NotConfigured &&
                  error is! VaultOpenElsewhere) ...[
                const SizedBox(height: Space.lg),
                VaultRecoveryButton(vaultName: vaultName!, reset: (_) => resetDeviceCopy!()),
              ],
              if (resetNativeDeviceCopy != null) ...[
                const SizedBox(height: Space.lg),
                DeviceVaultRecoveryButton(reset: resetNativeDeviceCopy!),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
