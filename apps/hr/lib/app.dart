// Dutiva HR, the app: the shared look (ADR-0017, HR's Lora titles), both
// languages, both themes, and where the person is: signing in, naming
// their organization, or in its workspace (ADR-0020). A workspace starts
// empty on purpose; no app ships a demo in any build (ADR-0019, decision 5).

import 'dart:async';

import 'package:dutiva_design/door_bar.dart';
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/places.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_design/hr.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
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
import 'package:flutter/services.dart';

import 'app_lock.dart';
import 'core_port.dart' show Failure, FailureKind;
import 'screens.dart';
import 'shell.dart';
import 'sign_in.dart';
import 'signing.dart';
import 'workspace.dart';

/// The prefix of every choice kept on this device.
const prefsApp = 'hr';
const themeKey = 'hr.theme';
const languageKey = 'hr.language';
const lockKey = 'hr.lock';

/// A sign-in code sent and not yet entered: `<ms since epoch>|<email>`.
/// Chrome on a phone may reload the tab while the person reads their mail;
/// this brings them back to the code instead of the start. Kept on this
/// device only, cleared once used or abandoned, and ignored past
/// [pendingCodeLife].
const pendingCodeKey = 'hr.pending_code';

/// How long a sent code is worth coming back to.
const pendingCodeLife = Duration(minutes: 30);

/// Keeps one choice; `null` removes it.
typedef PrefWriter = Future<void> Function(String key, String? value);

Future<void> _keepNothing(String key, String? value) async {}

/// The person's choices for this device: language, theme and the lock.
/// Kept in the platform's plain preferences (the browser's storage on the
/// web), not the encrypted copy: they hold nothing personal and apply
/// before the copy opens and after sign-out, as in Invest and Wellness.
class Prefs extends ChangeNotifier {
  Prefs({
    this.locale,
    this.themeMode = ThemeMode.system,
    this.lock = false,
    this.access = const AccessSettings(),
    this.write = _keepNothing,
    this.pendingCode,
  });

  /// From kept values; anything unknown follows the system.
  factory Prefs.fromStored({
    String? theme,
    String? language,
    String? pendingCode,
    bool lock = false,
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
    lock: lock,
    write: write,
  );

  final PrefWriter write;

  /// Null follows the system.
  Locale? locale;
  ThemeMode themeMode;

  /// The app asks the device to unlock it (Face ID, fingerprint, passcode;
  /// a passkey in the browser).
  bool lock;

  /// The sensory and access settings, every app's (ADR-0017).
  AccessSettings access;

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

  Future<void> setLock(bool on) async {
    lock = on;
    notifyListeners();
    await write(lockKey, on ? 'on' : null);
  }
}

/// How the lock asks the device, and whether it can; a test swaps in
/// fakes, the app never changes them.
Unlocker hrUnlock = deviceUnlock;
Unlocker hrEnroll = deviceEnroll;
LockSupport hrLockSupported = deviceLockSupported;

/// The build has no server set: said plainly, never a demo instead.
class NotConfigured implements Exception {
  const NotConfigured();
}

class HrApp extends StatefulWidget {
  const HrApp({
    super.key,
    required this.boot,
    required this.prefs,
    this.signToken,
    this.signingFrench = false,
    this.places,
    this.resetDeviceCopy,
  });

  /// The workspace, once the core is open.
  final Future<Workspace> boot;
  final Prefs prefs;

  /// A signing link's token: the page opens the public signing page
  /// instead, whoever is signed in on this device, or no one.
  final String? signToken;

  /// Whether the signing link asked for French; part of its reloadable
  /// address, independent of the language kept on this device.
  final bool signingFrench;

  /// Where the person is, in the browser's address bar and tab title; a
  /// test may hand in its own.
  final Places? places;

  /// Complete confirmed recovery for this device's unreadable encrypted copy.
  /// Null in the browser and in tests that do not exercise native recovery.
  final Future<void> Function()? resetDeviceCopy;

  @override
  State<HrApp> createState() => _HrAppState();
}

class _HrAppState extends State<HrApp> {
  late final Places _places =
      widget.places ??
      Places(
        start: widget.signToken == null
            ? null
            : signingPlace(widget.signToken!, french: widget.signingFrench),
      );
  late final _delegate = PlacesDelegate(places: _places, builder: _home);

  Future<Workspace> get boot => widget.boot;
  Prefs get prefs => widget.prefs;
  String? get signToken => widget.signToken;

  @override
  void dispose() {
    _delegate.dispose();
    super.dispose();
  }

  /// The doors' bar (sign-in, naming the organization): this app's mark
  /// and name, the light-or-dark and language switches, and on the web the
  /// way back to its page on dutiva.ca, as every Dutiva app draws it.
  Widget _doorBar(BuildContext context) {
    final fr = context.isFrench;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return DoorBar(
      mark: DoorMark.hr,
      name: context.t(HrCommon.appName),
      languageLabel: context.t(DoorText.languageSwitch),
      languageTooltip: context.t(DoorText.languageSwitchLabel),
      onLanguage: () => prefs.setLocale(fr ? supportedLocales.first : supportedLocales.last),
      themeTooltip: context.t(DoorText.switchTheme),
      themeIcon: Icon(dark ? LucideIcons.sun : LucideIcons.moon, size: 15),
      onTheme: () => prefs.setThemeMode(dark ? ThemeMode.light : ThemeMode.dark),
      siteTooltip: kIsWeb ? context.t(DoorText.backToSite) : null,
      onSite: kIsWeb
          ? () => launchUrl(
              Uri.parse(fr ? 'https://dutiva.ca/fr/rh' : 'https://dutiva.ca/hr'),
              webOnlyWindowName: '_self',
            )
          : null,
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: prefs,
    builder: (context, _) {
      // The browser's bar and the page under the app follow a theme chosen
      // in Settings, as the app does.
      paintBrowserBar(
        prefs.themeMode,
        light: DutivaTokens.light.floor,
        dark: DutivaTokens.dark.floor,
      );
      final light = _theme(Brightness.light);
      String title(BuildContext c) {
        _places.fallbackTitle = c.t(HrCommon.appName);
        return _places.title;
      }

      // The public signing page keeps its link address too: a reload or
      // share of `/sign/<token>` must return to the same page (places.dart).
      return MaterialApp.router(
        onGenerateTitle: title,
        debugShowCheckedModeBanner: false,
        theme: light,
        darkTheme: _theme(Brightness.dark),
        themeMode: prefs.themeMode,
        locale: prefs.locale,
        supportedLocales: supportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        localeResolutionCallback: _resolve,
        routerDelegate: _delegate,
        routeInformationParser: const PlacesParser(),
        builder: _frame,
      );
    },
  );

  static Locale _resolve(Locale? locale, Iterable<Locale> supported) =>
      locale?.languageCode == 'fr' ? supported.last : supported.first;

  // The system bars' icons follow the theme, light on dark, dark on light.
  // Sensory and access at the root, so every screen reads them the same
  // way: larger text on top of the device's, reduce motion joined to the
  // device's own. The keyboard's ring over everything, dialogs included.
  Widget _frame(BuildContext context, Widget? child) => FocusRingLayer(
    child: DoorBarScope(
      bar: _doorBar,
      child: MediaQuery(
        data: applyAccess(MediaQuery.of(context), prefs.access),
        child: AccessScope(
          settings: prefs.access,
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: systemBarsFor(Theme.of(context).brightness),
            // The lock covers the whole navigator, sheets and dialogs
            // included; never the public signing page, which no one signs
            // in to.
            child: HighContrastTheme(
              child: VaultSaveWarning(
                child: signToken != null
                    ? child!
                    : _LockGate(boot: boot, prefs: prefs, child: child!),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _home(BuildContext context) => FutureBuilder<Workspace>(
    future: boot,
    builder: (context, snap) {
      if (snap.hasError) {
        return switch (snap.error) {
          NotConfigured() => const _Message(HrAccess.notConfigured),
          // Another window has the copy: say so, and offer to take it.
          VaultOpenElsewhere() => const _Message(
            HrAccess.openElsewhere,
            action: HrAccess.useHere,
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
          _ => const _Message(HrAccess.storeError),
        };
      }
      final w = snap.data;
      if (w == null) {
        return const Scaffold(body: Center(child: CircularProgressIndicator.adaptive()));
      }
      if (signToken case final token?) return SigningPage(core: w.core, token: token);
      return _WorkspaceAutoSync(
        workspace: w,
        child: ListenableBuilder(
          listenable: w,
          builder: (context, _) => switch (w.stage) {
            Stage.opening => const Scaffold(
              body: Center(child: CircularProgressIndicator.adaptive()),
            ),
            Stage.signedOut => SignInScreen(workspace: w, prefs: prefs),
            Stage.needsOrganization => OrganizationDoor(workspace: w),
            Stage.ready => Shell(core: w.core, prefs: prefs, workspace: w, places: _places),
          },
        ),
      );
    },
  );
}

extension on _HrAppState {
  /// HR's look, with reading-friendly type when it is on, and quieter
  /// under low stimulation: no ripple on a tap, no shadow under anything.
  ThemeData _theme(Brightness b) {
    final base = accessTheme(hrTheme(b), prefs.access);
    if (!prefs.access.lowStimulation) return base;
    return base.copyWith(
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      shadowColor: Colors.transparent,
    );
  }
}

/// Syncs the opened workspace when the app returns to the foreground and
/// every fifteen minutes while it remains open. Connectivity's return is
/// the workspace's own trigger; a manual retry remains available either way.
class _WorkspaceAutoSync extends StatefulWidget {
  const _WorkspaceAutoSync({required this.workspace, required this.child});

  final Workspace workspace;
  final Widget child;

  @override
  State<_WorkspaceAutoSync> createState() => _WorkspaceAutoSyncState();
}

class _WorkspaceAutoSyncState extends State<_WorkspaceAutoSync> {
  late final AppLifecycleListener _lifecycle;
  late final Timer _every;

  /// How often an open app syncs on its own.
  static const syncEvery = Duration(minutes: 15);

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(widget.workspace.sync()));
    _every = Timer.periodic(syncEvery, (_) => unawaited(widget.workspace.sync()));
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _every.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The lock over the signed-in app, once the copy has opened.
class _LockGate extends StatefulWidget {
  const _LockGate({required this.boot, required this.prefs, required this.child});
  final Future<Workspace> boot;
  final Prefs prefs;
  final Widget child;

  @override
  State<_LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<_LockGate> {
  Workspace? _w;

  @override
  void initState() {
    super.initState();
    widget.boot.then((w) {
      if (!mounted) return;
      w.addListener(_changed);
      setState(() => _w = w);
    }, onError: (_) {});
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    _w?.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = _w;
    final prefs = widget.prefs;
    final ready = w != null && w.stage != Stage.opening;
    return AppLock(
      ready: ready,
      enabled: ready && prefs.lock && w.stage == Stage.ready,
      title: context.t(HrCommon.locked),
      unlockLabel: context.t(HrCommon.unlock),
      reason: context.t(HrCommon.unlockReason),
      unlock: hrUnlock,
      signOut: w == null
          ? null
          : LockSignOut(
              label: context.t(HrAccess.signOut),
              body: context.t(HrAccess.signOutNote),
              cancelLabel: context.t(HrAccess.cancel),
              run: () async {
                await w.signOut();
                await prefs.setLock(false);
              },
            ),
      child: widget.child,
    );
  }
}

void _useHere() => takeOverVault('hr');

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
