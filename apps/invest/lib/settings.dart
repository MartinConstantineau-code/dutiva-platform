// Appearance and language, chosen by the member or left to the system.
// Kept in the platform's plain preferences, not the encrypted book: they
// hold nothing personal and must apply before the book opens and after
// sign-out.

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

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

/// The app bar's settings button. [extra] adds rows below the shared ones
/// (the ledger adds sign-out).
class SettingsButton extends StatelessWidget {
  const SettingsButton({super.key, this.extra = const []});
  final List<Widget> extra;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: context.t(S.settings),
      icon: const Icon(LucideIcons.settings),
      onPressed: () => showSettings(context, extra: extra),
    );
  }
}

Future<void> showSettings(BuildContext context, {List<Widget> extra = const []}) {
  final prefs = PrefsScope.of(context);
  final panel = _SettingsPanel(prefs: prefs, extra: extra);
  if (MediaQuery.sizeOf(context).width >= wideBreakpoint) {
    return showDialog(
      context: context,
      builder: (_) => Dialog(
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: panel),
      ),
    );
  }
  // Scroll-controlled and scrollable: the panel grows (memories, sign-out)
  // and must still fit a short phone or a landscape window.
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => SingleChildScrollView(child: panel),
  );
}

class _SettingsPanel extends StatelessWidget {
  const _SettingsPanel({required this.prefs, required this.extra});
  final Prefs prefs;
  final List<Widget> extra;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: prefs,
      builder: (context, _) {
        final t = DutivaTokens.of(context);
        String version;
        try {
          version = coreVersion();
        } on Object {
          // No native library (tests): leave the line out.
          version = '';
        }
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.xl, Space.sm, Space.xl, Space.xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(context.t(S.settings), style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: Space.lg),
                Text(context.t(S.appearance), style: TextStyle(color: t.text2)),
                const SizedBox(height: Space.sm),
                SegmentedButton<ThemeMode>(
                  segments: [
                    ButtonSegment(value: ThemeMode.system, label: Text(context.t(S.followSystem))),
                    ButtonSegment(value: ThemeMode.light, label: Text(context.t(S.light))),
                    ButtonSegment(value: ThemeMode.dark, label: Text(context.t(S.dark))),
                  ],
                  selected: {prefs.themeMode},
                  onSelectionChanged: (s) => prefs.setTheme(s.first),
                  showSelectedIcon: false,
                ),
                const SizedBox(height: Space.lg),
                Text(context.t(S.language), style: TextStyle(color: t.text2)),
                const SizedBox(height: Space.sm),
                SegmentedButton<String>(
                  segments: [
                    ButtonSegment(value: '', label: Text(context.t(S.followSystem))),
                    ButtonSegment(value: 'en', label: Text(context.t(S.english))),
                    ButtonSegment(value: 'fr', label: Text(context.t(S.french))),
                  ],
                  selected: {prefs.language ?? ''},
                  onSelectionChanged: (s) => prefs.setLanguage(s.first.isEmpty ? null : s.first),
                  showSelectedIcon: false,
                ),
                ...extra,
                if (version.isNotEmpty) ...[
                  const SizedBox(height: Space.lg),
                  Text(
                    context.tf(S.coreVersion, {'version': version}),
                    style: TextStyle(color: t.text3, fontSize: TypeScale.label),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
