// Dutiva HR, the app: the shared look (ADR-0017, HR's Lora titles), both
// languages, both themes, and the shell. A workspace starts empty on
// purpose; no app ships a demo in any build (ADR-0019, decision 5).

import 'package:dutiva_design/hr.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'core_port.dart';
import 'shell.dart';

/// The person's choices for this device: language and theme. Kept for the
/// session today; they persist once the app has a store.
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

class HrApp extends StatelessWidget {
  const HrApp({super.key, required this.core, required this.prefs});

  final CorePort core;
  final Prefs prefs;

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
      home: Shell(core: core, prefs: prefs),
    ),
  );
}
