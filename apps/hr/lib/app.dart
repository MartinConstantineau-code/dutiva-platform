// Dutiva HR, the app: the shared look (ADR-0017, HR's Lora titles), both
// languages, both themes, and where the person is: signing in, naming
// their organization, or in its workspace (ADR-0020). A workspace starts
// empty on purpose; no app ships a demo in any build (ADR-0019, decision 5).

import 'package:dutiva_design/hr.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'screens.dart';
import 'shell.dart';
import 'sign_in.dart';
import 'signing.dart';
import 'workspace.dart';

/// The person's choices for this device: language and theme. Kept for the
/// session today; they persist once the app keeps preferences.
class Prefs extends ChangeNotifier {
  Prefs({this.locale, this.themeMode = ThemeMode.system});

  /// Null follows the system.
  Locale? locale;
  ThemeMode themeMode;

  void setLocale(Locale? value) {
    locale = value;
    notifyListeners();
  }

  void setThemeMode(ThemeMode value) {
    themeMode = value;
    notifyListeners();
  }
}

/// The build has no server set: said plainly, never a demo instead.
class NotConfigured implements Exception {
  const NotConfigured();
}

class HrApp extends StatelessWidget {
  const HrApp({super.key, required this.boot, required this.prefs, this.signToken});

  /// The workspace, once the core is open.
  final Future<Workspace> boot;
  final Prefs prefs;

  /// A signing link's token: the page opens the public signing page
  /// instead, whoever is signed in on this device, or no one.
  final String? signToken;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: prefs,
    builder: (context, _) => MaterialApp(
      onGenerateTitle: (c) => c.t(HrCommon.appName),
      debugShowCheckedModeBanner: false,
      theme: hrTheme(Brightness.light),
      darkTheme: hrTheme(Brightness.dark),
      themeMode: prefs.themeMode,
      locale: prefs.locale,
      supportedLocales: supportedLocales,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      localeResolutionCallback: (locale, supported) =>
          locale?.languageCode == 'fr' ? supported.last : supported.first,
      // The system bars' icons follow the theme, light on dark, dark on light.
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: systemBarsFor(Theme.of(context).brightness),
        child: child!,
      ),
      home: FutureBuilder<Workspace>(
        future: boot,
        builder: (context, snap) {
          if (snap.hasError) {
            return _Message(
              snap.error is NotConfigured ? HrAccess.notConfigured : HrAccess.storeError,
            );
          }
          final w = snap.data;
          if (w == null) {
            return const Scaffold(body: Center(child: CircularProgressIndicator.adaptive()));
          }
          if (signToken case final token?) return SigningPage(core: w.core, token: token);
          return ListenableBuilder(
            listenable: w,
            builder: (context, _) => switch (w.stage) {
              Stage.opening => const Scaffold(
                body: Center(child: CircularProgressIndicator.adaptive()),
              ),
              Stage.signedOut => SignInScreen(workspace: w),
              Stage.needsOrganization => OrganizationDoor(workspace: w),
              Stage.ready => Shell(core: w.core, prefs: prefs, workspace: w),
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
