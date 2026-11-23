// Dutiva Press, the app: the shared look (ADR-0017), both languages, both
// themes, and where the person is: signing in, naming their organization,
// or at its desk (ADR-0022). A desk starts empty on purpose; no app ships a
// demo in any build (ADR-0019, decision 5).

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/press.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'shell.dart';
import 'sign_in.dart';
import 'ui.dart';
import 'workspace.dart';

/// The prefix of every choice kept on this device.
const prefsApp = 'press';
const themeKey = 'press.theme';
const languageKey = 'press.language';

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

class PressApp extends StatelessWidget {
  const PressApp({super.key, required this.boot, required this.prefs});

  /// The desk, once the core is open.
  final Future<Workspace> boot;
  final Prefs prefs;

  ThemeData _theme(Brightness b) {
    final base = accessTheme(
      dutivaTheme(b == Brightness.dark ? DutivaTokens.dark : DutivaTokens.light, b),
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
    builder: (context, _) => MaterialApp(
      onGenerateTitle: (c) => c.t(PressCommon.appName),
      debugShowCheckedModeBanner: false,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      themeMode: prefs.themeMode,
      locale: prefs.locale,
      supportedLocales: supportedLocales,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      localeResolutionCallback: (locale, supported) =>
          locale?.languageCode == 'fr' ? supported.last : supported.first,
      builder: (context, child) => MediaQuery(
        data: applyAccess(MediaQuery.of(context), prefs.access),
        child: AccessScope(
          settings: prefs.access,
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: systemBarsFor(Theme.of(context).brightness),
            child: child!,
          ),
        ),
      ),
      home: FutureBuilder<Workspace>(
        future: boot,
        builder: (context, snap) {
          if (snap.hasError) {
            return _Message(
              snap.error is NotConfigured ? PressCommon.notConfigured : PressCommon.storeError,
            );
          }
          final w = snap.data;
          if (w == null) {
            return const Scaffold(body: Center(child: CircularProgressIndicator.adaptive()));
          }
          return ListenableBuilder(
            listenable: w,
            builder: (context, _) => switch (w.stage) {
              Stage.opening => const Scaffold(
                body: Center(child: CircularProgressIndicator.adaptive()),
              ),
              Stage.signedOut => SignInScreen(workspace: w),
              Stage.needsOrganization => OrganizationDoor(workspace: w),
              Stage.ready => Shell(prefs: prefs, workspace: w),
            },
          );
        },
      ),
    ),
  );
}

class _Message extends StatelessWidget {
  const _Message(this.text);
  final Msg text;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: Padding(padding: const EdgeInsets.all(Space.lg), child: Quiet(context.t(text))),
      ),
    ),
  );
}
