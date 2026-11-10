// Appearance and language, chosen by the member or left to the system.
// Kept in the platform's plain preferences, not the encrypted book: they
// hold nothing personal and must apply before the book opens and after
// sign-out.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'strings.dart';

const themeKey = 'invest.theme';
const languageKey = 'invest.language';

typedef PrefWriter = Future<void> Function(String key, String? value);

class Prefs extends ChangeNotifier {
  Prefs({this.themeMode = ThemeMode.system, this.language, required this.write});

  /// From stored values; anything unknown falls back to the system.
  factory Prefs.fromStored({String? theme, String? language, required PrefWriter write}) => Prefs(
    themeMode: ThemeMode.values.where((m) => m.name == theme).firstOrNull ?? ThemeMode.system,
    language: language == 'en' || language == 'fr' ? language : null,
    write: write,
  );

  /// Persists one setting; `null` removes it.
  final PrefWriter write;
  ThemeMode themeMode;

  /// `en`, `fr`, or null for the system language.
  String? language;

  /// The locale to force, or null to follow the system.
  Locale? get locale => switch (language) {
    'fr' => supportedLocales.last,
    'en' => supportedLocales.first,
    _ => null,
  };

  Future<void> setTheme(ThemeMode mode) async {
    themeMode = mode;
    notifyListeners();
    await write(themeKey, mode == ThemeMode.system ? null : mode.name);
  }

  Future<void> setLanguage(String? code) async {
    language = code;
    notifyListeners();
    await write(languageKey, code);
  }
}

/// Makes [Prefs] reachable from any screen.
class PrefsScope extends InheritedNotifier<Prefs> {
  const PrefsScope({super.key, required Prefs prefs, required super.child})
    : super(notifier: prefs);

  static Prefs of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PrefsScope>()!.notifier!;
}

/// The sign-in screen's settings button: appearance and language before
/// anyone is signed in. Signed in, the You tab holds them.
class SettingsButton extends StatelessWidget {
  const SettingsButton({super.key});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: context.t(S.settings),
      icon: const Icon(LucideIcons.settings),
      onPressed: () => showSettings(context),
    );
  }
}

Future<void> showSettings(BuildContext context) {
  final prefs = PrefsScope.of(context);
  final panel = _SettingsPanel(prefs: prefs);
  if (MediaQuery.sizeOf(context).width >= wideBreakpoint) {
    return showDialog(
      context: context,
      builder: (_) => Dialog(
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: panel),
      ),
    );
  }
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => SingleChildScrollView(child: panel),
  );
}

class _SettingsPanel extends StatelessWidget {
  const _SettingsPanel({required this.prefs});
  final Prefs prefs;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.xl, Space.sm, Space.xl, Space.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.t(S.settings), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: Space.lg),
            PreferenceControls(prefs: prefs),
          ],
        ),
      ),
    );
  }
}

/// Appearance and language, as native segmented controls.
class PreferenceControls extends StatelessWidget {
  const PreferenceControls({super.key, required this.prefs});
  final Prefs prefs;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: prefs,
      builder: (context, _) {
        final t = DutivaTokens.of(context);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.t(S.appearance), style: TextStyle(color: t.text2)),
            const SizedBox(height: Space.sm),
            AdaptiveChoice<ThemeMode>(
              options: {
                ThemeMode.system: context.t(S.followSystem),
                ThemeMode.light: context.t(S.light),
                ThemeMode.dark: context.t(S.dark),
              },
              selected: prefs.themeMode,
              onChanged: prefs.setTheme,
            ),
            const SizedBox(height: Space.lg),
            Text(context.t(S.language), style: TextStyle(color: t.text2)),
            const SizedBox(height: Space.sm),
            AdaptiveChoice<String>(
              options: {
                '': context.t(S.followSystem),
                'en': context.t(S.english),
                'fr': context.t(S.french),
              },
              selected: prefs.language ?? '',
              onChanged: (v) => prefs.setLanguage(v.isEmpty ? null : v),
            ),
          ],
        );
      },
    );
  }
}

/// The core's version, or '' where no native library is loaded (tests).
String coreVersionOrEmpty() {
  try {
    return coreVersion();
  } on Object {
    return '';
  }
}
