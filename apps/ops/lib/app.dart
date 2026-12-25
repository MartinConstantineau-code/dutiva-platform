// Dutiva Ops, the app: the shared look (ADR-0017), both languages, both
// themes, and where the person is: signing in, naming their organization,
// told their access ended, or at work (ADR-0023). An organization starts
// empty on purpose; no app ships a demo in any build (ADR-0019, decision 5).

import 'package:dutiva_design/places.dart';
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/door_bar.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_design/hr.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/ops.dart';
import 'package:flutter/services.dart';
import 'package:dutiva_sync/dutiva_sync.dart';
import 'package:dutiva_vault/dutiva_vault.dart';
import 'package:dutiva_web/browser_bar.dart';
import 'package:dutiva_web/web_vault.dart'
    show
        VaultOpenElsewhere,
        VaultRecoveryButton,
        WebVaultOpenFailure,
        WebVaultUnsupportedFailure,
        VaultSaveWarning,
        takeOverVault;
import 'package:material_ui/material_ui.dart';

import 'core_port.dart' show Failure, FailureKind;
import 'shell.dart';
import 'sign_in.dart';
import 'ui.dart';
import 'workspace.dart';

/// The prefix of every choice kept on this device.
const prefsApp = 'ops';
const themeKey = 'ops.theme';
const languageKey = 'ops.language';

/// Keeps one choice; `null` removes it.
typedef PrefWriter = Future<void> Function(String key, String? value);

Future<void> _keepNothing(String key, String? value) async {}

/// The person's choices for this device: language, theme, sensory and
/// access. Kept in the platform's plain preferences, not the encrypted
/// copy: they hold nothing personal and apply before the copy opens.
class Prefs extends ChangeNotifier {
  Prefs({
    this.locale,
    this.themeMode = ThemeMode.system,
    this.access = const AccessSettings(),
    this.write = _keepNothing,
  });

  /// From kept values; anything unknown follows the system.
  factory Prefs.fromStored({
    String? theme,
    String? language,
    AccessSettings access = const AccessSettings(),
    required PrefWriter write,
  }) => Prefs(
    access: access,
    themeMode: ThemeMode.values.where((m) => m.name == theme).firstOrNull ?? ThemeMode.system,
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

  /// The sensory and access settings, every app's (ADR-0017).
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
}

/// The build has no server set: said plainly, never a demo instead.
class NotConfigured implements Exception {
  const NotConfigured();
}

class OpsApp extends StatefulWidget {
  const OpsApp({
    super.key,
    required this.boot,
    required this.prefs,
    this.places,
    this.resetDeviceCopy,
  });

  /// The records, once the core is open.
  final Future<Workspace> boot;
  final Prefs prefs;

  /// Where the person is, in the browser's address bar and tab title; a
  /// test may hand in its own.
  final Places? places;

  /// Complete confirmed recovery for this device's unreadable encrypted copy.
  /// Null in the browser and in tests that do not exercise native recovery.
  final Future<void> Function()? resetDeviceCopy;

  @override
  State<OpsApp> createState() => _OpsAppState();
}

class _OpsAppState extends State<OpsApp> {
  late final Places _places = widget.places ?? Places();
  late final _delegate = PlacesDelegate(places: _places, builder: _home);

  Future<Workspace> get boot => widget.boot;
  Prefs get prefs => widget.prefs;

  @override
  void dispose() {
    _delegate.dispose();
    super.dispose();
  }

  ThemeData _theme(Brightness b) {
    final base = accessTheme(
      // Lora titles, as HR's (ADR-0017, point 3).
      hrTheme(b),
      prefs.access,
    );
    if (!prefs.access.lowStimulation) return base;
    return base.copyWith(
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      shadowColor: Colors.transparent,
    );
  }

  /// The doors' bar (sign-in, naming the organization): this app's mark
  /// and name, the light-or-dark and language switches, and on the web the
  /// way back to its page on dutiva.ca, as every Dutiva app draws it.
  Widget _doorBar(BuildContext context) {
    final fr = context.isFrench;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return DoorBar(
      mark: DoorMark.ops,
      name: context.t(OpsCommon.appName),
      languageLabel: context.t(DoorText.languageSwitch),
      languageTooltip: context.t(DoorText.languageSwitchLabel),
      onLanguage: () => prefs.setLocale(fr ? supportedLocales.first : supportedLocales.last),
      themeTooltip: context.t(DoorText.switchTheme),
      themeIcon: Icon(dark ? LucideIcons.sun : LucideIcons.moon, size: 15),
      onTheme: () => prefs.setThemeMode(dark ? ThemeMode.light : ThemeMode.dark),
      siteTooltip: kIsWeb ? context.t(DoorText.backToSite) : null,
      onSite: kIsWeb
          ? () => launchUrl(
              Uri.parse(fr ? 'https://dutiva.ca/fr/ops' : 'https://dutiva.ca/ops'),
              webOnlyWindowName: '_self',
            )
          : null,
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: prefs,
    builder: (context, _) {
      // The browser's bar and the page under the app follow a theme
      // chosen in Settings, as the app does.
      paintBrowserBar(
        prefs.themeMode,
        light: DutivaTokens.light.floor,
        dark: DutivaTokens.dark.floor,
      );
      return MaterialApp.router(
        onGenerateTitle: (c) {
          _places.fallbackTitle = c.t(OpsCommon.appName);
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
          child: DoorBarScope(
            bar: _doorBar,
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
          NotConfigured() => const _Message(OpsCommon.notConfigured),
          // Another window has the copy: say so, and offer to take it.
          VaultOpenElsewhere() => const _Message(
            OpsCommon.openElsewhere,
            action: OpsCommon.useHere,
            onAction: _useHere,
          ),
          WebVaultUnsupportedFailure() => const _Message(FrameText.browserCopyUnsupported),
          WebVaultOpenFailure(:final vaultName) => _Message(
            FrameText.browserCopyNotOpened,
            recovery: VaultRecoveryButton(vaultName: vaultName),
          ),
          NativeKeyStoreFailure() => const _Message(FrameText.keyStoreNotUsed),
          Failure(kind: FailureKind.storeLocked) when widget.resetDeviceCopy != null => _Message(
            FrameText.deviceCopyNotOpened,
            recovery: DeviceVaultRecoveryButton(reset: widget.resetDeviceCopy!),
          ),
          _ => const _Message(OpsCommon.storeError),
        };
      }
      final w = snap.data;
      if (w == null) {
        return const Scaffold(body: Center(child: CircularProgressIndicator.adaptive()));
      }
      return SyncTriggers(
        sync: w.sync,
        child: ListenableBuilder(
          listenable: w,
          builder: (context, _) => switch (w.stage) {
            Stage.opening => const Scaffold(
              body: Center(child: CircularProgressIndicator.adaptive()),
            ),
            Stage.signedOut => SignInScreen(workspace: w),
            Stage.needsOrganization => OrganizationDoor(workspace: w),
            Stage.expired => ExpiredDoor(workspace: w),
            Stage.closing => ClosingDoor(workspace: w),
            Stage.ready => Shell(places: _places, prefs: prefs, workspace: w),
          },
        ),
      );
    },
  );
}

void _useHere() => takeOverVault('ops');

class _Message extends StatelessWidget {
  const _Message(this.text, {this.action, this.onAction, this.recovery});
  final Msg text;
  final Msg? action;
  final VoidCallback? onAction;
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
              if (action case final a?) ...[
                const SizedBox(height: Space.lg),
                FilledButton(
                  key: const ValueKey('use-here'),
                  onPressed: onAction,
                  child: Text(context.t(a)),
                ),
              ],
              if (recovery case final r?) ...[const SizedBox(height: Space.lg), r],
            ],
          ),
        ),
      ),
    ),
  );
}
