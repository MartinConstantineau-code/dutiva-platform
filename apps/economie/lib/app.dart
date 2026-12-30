// The app's composition root: preferences, theme, accessibility, browser
// places, and opening the product's private vault. Économie is accountless:
// opening means opening the encrypted local ledger, never signing in.

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_bridge/economie.dart';
import 'package:dutiva_design/economie.dart';
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/places.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/economie.dart';
import 'package:dutiva_vault/dutiva_vault.dart';
import 'package:dutiva_web/browser_bar.dart';
import 'package:dutiva_web/web_vault.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'native_reset.dart';
import 'setup.dart';
import 'shell.dart';
import 'ui.dart';
import 'web_core.dart';
import 'workspace.dart';

/// The preference names are product-scoped but otherwise identical across
/// Dutiva apps.
const prefsApp = 'economie';
const themeKey = '$prefsApp.theme';
const languageKey = '$prefsApp.language';
const paletteKey = '$prefsApp.palette';
const setupDoneKey = '$prefsApp.setup.done';

/// Opens the real Rust vault on this device or in this browser.
Future<Workspace> openWorkspace() async {
  await RustLibEconomie.init();
  final EconomieCore core;
  var vaultGeneration = 0;
  if (kIsWeb) {
    core = await openWebCore();
  } else {
    vaultGeneration = await readNativeVaultGeneration();
    core = await openNativeEconomieVault(vaultGeneration);
  }
  return Workspace.open(RustEconomieCore(core), vaultGeneration: vaultGeneration);
}

typedef PrefWriter = Future<void> Function(String key, String? value);

Future<void> _keepNothing(String key, String? value) async {}

/// The person's choices for this device: language, theme, sensory and
/// access. Kept in the platform's plain preferences, not the encrypted
/// ledger: they hold nothing personal and apply before the ledger opens.
class Prefs extends ChangeNotifier {
  Prefs({
    this.locale,
    this.themeMode = ThemeMode.system,
    this.palette = EconomiePaletteChoice.forest,
    this.setupDone = false,
    this.access = const AccessSettings(),
    this.write = _keepNothing,
  });

  /// From kept values; anything unknown follows the system.
  factory Prefs.fromStored({
    String? theme,
    String? language,
    String? palette,
    bool setupDone = false,
    AccessSettings access = const AccessSettings(),
    required PrefWriter write,
  }) => Prefs(
    access: access,
    setupDone: setupDone,
    palette:
        EconomiePaletteChoice.values.where((choice) => choice.name == palette).firstOrNull ??
        EconomiePaletteChoice.forest,
    themeMode: ThemeMode.values.where((mode) => mode.name == theme).firstOrNull ?? ThemeMode.system,
    locale: switch (language) {
      'fr' => supportedLocales.last,
      'en' => supportedLocales.first,
      _ => null,
    },
    write: write,
  );

  final PrefWriter write;

  /// Null follows the system.
  Locale? locale;
  ThemeMode themeMode;
  EconomiePaletteChoice palette;
  bool setupDone;
  AccessSettings access;

  Future<void> setAccess(AccessSetting setting, bool on) async {
    access = access.with_(setting, on);
    notifyListeners();
    await write(setting.key(prefsApp), on ? 'on' : null);
  }

  Future<void> setLocale(Locale? value) async {
    locale = value;
    notifyListeners();
    await write(languageKey, value?.languageCode);
  }

  Future<void> setThemeMode(ThemeMode value) async {
    themeMode = value;
    notifyListeners();
    await write(themeKey, value == ThemeMode.system ? null : value.name);
  }

  Future<void> setPalette(EconomiePaletteChoice value) async {
    palette = value;
    notifyListeners();
    await write(paletteKey, value == EconomiePaletteChoice.forest ? null : value.name);
  }

  Future<void> markSetupDone() async {
    setupDone = true;
    notifyListeners();
    await write(setupDoneKey, 'done');
  }

  Future<void> reopenSetup() async {
    setupDone = false;
    notifyListeners();
    await write(setupDoneKey, null);
  }
}

class EconomieApp extends StatefulWidget {
  const EconomieApp({
    super.key,
    required this.boot,
    required this.prefs,
    this.places,
    this.aiSurfaceEnabled = const bool.fromEnvironment('ECONOMIE_AI_SURFACE'),
  });

  /// The workspace once the private vault is open.
  final Future<Workspace> boot;
  final Prefs prefs;

  /// Where the person is, in the browser's address bar and tab title; a test
  /// may hand in its own.
  final Places? places;

  /// Whether the deferred model-backed insight surface is exposed. It stays
  /// off unless stronger endpoint evidence enables it deliberately.
  final bool aiSurfaceEnabled;

  @override
  State<EconomieApp> createState() => _EconomieAppState();
}

class _EconomieAppState extends State<EconomieApp> {
  late final Places _places = widget.places ?? Places(start: kIsWeb ? Uri.base : null);
  late final PlacesDelegate _delegate = PlacesDelegate(places: _places, builder: _home);

  Future<Workspace> get boot => widget.boot;
  Prefs get prefs => widget.prefs;

  @override
  void dispose() {
    _delegate.dispose();
    super.dispose();
  }

  ThemeData _theme(Brightness brightness) {
    final base = accessTheme(
      economieTheme(economiePaletteTokens(prefs.palette, brightness), brightness),
      prefs.access,
    );
    if (!prefs.access.lowStimulation) return base;
    return base.copyWith(
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      shadowColor: Colors.transparent,
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: prefs,
    builder: (context, _) {
      paintBrowserBar(
        prefs.themeMode,
        light: economiePaletteTokens(prefs.palette, Brightness.light).floor,
        dark: economiePaletteTokens(prefs.palette, Brightness.dark).floor,
      );
      return MaterialApp.router(
        onGenerateTitle: (context) {
          _places.fallbackTitle = context.t(EconomieCommon.appName);
          return _places.title;
        },
        debugShowCheckedModeBanner: false,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        themeMode: prefs.themeMode,
        locale: prefs.locale,
        supportedLocales: supportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        localeResolutionCallback: (locale, supported) =>
            locale?.languageCode == 'fr' ? supported.last : supported.first,
        builder: (context, child) => FocusRingLayer(
          child: MediaQuery(
            data: applyAccess(MediaQuery.of(context), prefs.access),
            child: AccessScope(
              settings: prefs.access,
              child: AnnotatedRegion<SystemUiOverlayStyle>(
                value: systemBarsFor(Theme.of(context).brightness),
                child: HighContrastTheme(child: VaultSaveWarning(child: child!)),
              ),
            ),
          ),
        ),
        routerDelegate: _delegate,
        routeInformationParser: const PlacesParser(),
      );
    },
  );

  Widget _home(BuildContext context) => FutureBuilder<Workspace>(
    future: boot,
    builder: (context, snap) {
      if (snap.hasError) {
        return switch (snap.error) {
          VaultOpenElsewhere() => const _Message(EconomieCommon.openElsewhere, useHere: true),
          WebVaultUnsupportedFailure() => const _Message(FrameText.browserCopyUnsupported),
          WebVaultOpenFailure(:final vaultName) => _Message(
            FrameText.browserCopyNotOpened,
            recovery: VaultRecoveryButton(vaultName: vaultName),
          ),
          NativeKeyStoreFailure() => const _Message(FrameText.keyStoreNotUsed),
          _ => const _Message(EconomieCommon.openingFailed),
        };
      }
      final workspace = snap.data;
      if (workspace == null) {
        return const Scaffold(body: Center(child: CircularProgressIndicator.adaptive()));
      }
      if (workspace.accounts.isEmpty && !prefs.setupDone) {
        return SetupScreen(prefs: prefs, workspace: workspace);
      }
      return Shell(
        places: _places,
        prefs: prefs,
        workspace: workspace,
        aiSurfaceEnabled: widget.aiSurfaceEnabled,
      );
    },
  );
}

class _Message extends StatelessWidget {
  const _Message(this.text, {this.useHere = false, this.recovery});

  final Msg text;
  final bool useHere;
  final Widget? recovery;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(Space.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Quiet(context.t(text)),
              if (useHere) ...[
                const SizedBox(height: Space.lg),
                FilledButton(
                  key: const ValueKey('use-here'),
                  onPressed: () => takeOverVault(webVaultName),
                  child: Text(context.t(EconomieCommon.useHere)),
                ),
              ],
              if (recovery case final recovery?) ...[const SizedBox(height: Space.lg), recovery],
            ],
          ),
        ),
      ),
    ),
  );
}
