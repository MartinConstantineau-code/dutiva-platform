import 'dart:async';

// Dutiva Careers, the candidate's app: the shared look (ADR-0017), both
// languages, both themes, and where the person is: signing in, or at their
// own board, applications, Claire and profile (ADR-0026). It starts empty on
// purpose; no app ships a demo in any build (ADR-0019, decision 5).

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_design/places.dart';
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/hr.dart';
import 'package:dutiva_design/wellness.dart' show WellnessTokens;
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/careers.dart';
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
import 'incoming_links.dart';
import 'shell.dart';
import 'sign_in.dart';
import 'ui.dart';
import 'workspace.dart';

/// The prefix of every choice kept on this device.
const prefsApp = 'careers';
const themeKey = 'careers.theme';
const languageKey = 'careers.language';

/// A sign-in code sent and not yet entered: `<ms since epoch>|<email>`.
/// Chrome on a phone may reload the tab while the person reads their mail;
/// this brings them back to the code instead of the start. Kept on this
/// device only, cleared once used or abandoned, and ignored past
/// [pendingCodeLife].
const pendingCodeKey = 'careers.pending_code';

/// How long a sent code is worth coming back to.
const pendingCodeLife = Duration(minutes: 30);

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
    this.pendingCode,
  });

  /// From kept values; anything unknown follows the system.
  factory Prefs.fromStored({
    String? theme,
    String? language,
    String? pendingCode,
    AccessSettings access = const AccessSettings(),
    required PrefWriter write,
  }) => Prefs(
    access: access,
    pendingCode: pendingCode,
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

  /// The kept [pendingCodeKey] value, as stored.
  String? pendingCode;

  /// The email a code was sent to, if that was within [pendingCodeLife].
  String? get pendingCodeEmail {
    final kept = pendingCode;
    final bar = kept?.indexOf('|') ?? -1;
    if (kept == null || bar < 1) return null;
    final at = int.tryParse(kept.substring(0, bar));
    if (at == null) return null;
    final age = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(at));
    if (age.isNegative || age > pendingCodeLife) return null;
    return kept.substring(bar + 1);
  }

  /// Keeps (or, with null, forgets) the email a code was just sent to.
  Future<void> setPendingCode(String? email) async {
    pendingCode = email == null ? null : '${DateTime.now().millisecondsSinceEpoch}|$email';
    await write(pendingCodeKey, pendingCode);
  }

  Future<void> setThemeMode(ThemeMode value) async {
    themeMode = value;
    notifyListeners();
    await write(themeKey, value == ThemeMode.system ? null : value.name);
  }
}

/// Careers' theme: the shared palette and HR's Lora titles (ADR-0017),
/// with Wellness's feature tokens alongside for the board's dusk banner
/// (the founder's direction, 2026-11-24: one family of apps, Careers still
/// a job board).
ThemeData careersTheme(Brightness b) {
  final base = hrTheme(b);
  return base.copyWith(
    extensions: [
      ...base.extensions.values,
      b == Brightness.dark ? WellnessTokens.dark : WellnessTokens.light,
    ],
  );
}

/// The build has no server set: said plainly, never a demo instead.
class NotConfigured implements Exception {
  const NotConfigured();
}

class CareersApp extends StatefulWidget {
  const CareersApp({
    super.key,
    required this.boot,
    required this.prefs,
    this.places,
    this.links,
    this.resetDeviceCopy,
  });

  /// The candidate's records, once the core is open.
  final Future<Workspace> boot;
  final Prefs prefs;

  /// Links the phone or tablet hands the app while it runs (none on web).
  final Stream<String>? links;

  /// Where the person is, in the browser's address bar and tab title; a
  /// test may hand in its own.
  final Places? places;

  /// Complete confirmed recovery for this device's unreadable encrypted copy.
  /// Null in the browser and in tests that do not exercise native recovery.
  final Future<void> Function()? resetDeviceCopy;

  @override
  State<CareersApp> createState() => _CareersAppState();
}

class _CareersAppState extends State<CareersApp> {
  late final Places _places = widget.places ?? Places();
  late final _delegate = PlacesDelegate(places: _places, builder: _home);

  Future<Workspace> get boot => widget.boot;
  Prefs get prefs => widget.prefs;
  StreamSubscription<String>? _links;

  @override
  void initState() {
    super.initState();
    _links = widget.links?.where(isCareersLink).listen((url) => unawaited(_incoming(url)));
  }

  /// A link that opens a signed-in app as a sign-in link is left alone: it
  /// belongs to another account. A posting link is kept through signing in
  /// or opened at once in the shell.
  Future<void> _incoming(String url) async {
    try {
      final w = await boot;
      if (isSignInLink(url)) {
        if (w.stage == Stage.ready) return;
        await w.acceptIncomingLink(url);
        return;
      }
      final link = portalLink(Uri.parse(url));
      if (link != null) w.openPortalLink(link);
    } on Object catch (e) {
      debugPrint('careers: link not accepted: ${e.runtimeType}');
    }
  }

  @override
  void dispose() {
    unawaited(_links?.cancel());
    _delegate.dispose();
    super.dispose();
  }

  ThemeData _theme(Brightness b) {
    final base = accessTheme(careersTheme(b), prefs.access);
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
      // The browser's bar and the page under the app follow a theme
      // chosen in Settings, as the app does.
      paintBrowserBar(
        prefs.themeMode,
        light: DutivaTokens.light.floor,
        dark: DutivaTokens.dark.floor,
      );
      return MaterialApp.router(
        onGenerateTitle: (c) {
          _places.fallbackTitle = c.t(CareersCommon.appName);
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
          NotConfigured() => const _Message(CareersCommon.notConfigured),
          // Another window has the copy: say so, and offer to take it.
          VaultOpenElsewhere() => const _Message(
            CareersCommon.openElsewhere,
            action: CareersCommon.useHere,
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
          _ => const _Message(CareersCommon.storeError),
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
            Stage.signedOut => SignInScreen(
              key: ValueKey(w.linkRefusals),
              workspace: w,
              prefs: prefs,
            ),
            Stage.ready => Shell(places: _places, prefs: prefs, workspace: w),
          },
        ),
      );
    },
  );
}

void _useHere() => takeOverVault('careers');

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
