// Sensory and access settings, the same in every Dutiva app (ADR-0017,
// decision 4): low stimulation, reduce motion, larger text,
// reading-friendly type, hide counts and focus. Kept on the device in the
// platform's plain preferences, never synced, under the same names in
// every app (`<app>.low_stimulation`…).
//
// What every app does the same way lives here: larger text (one step on
// top of the device's own size), reduce motion (joins the device's own
// setting), reading-friendly type (the face stays, the lines loosen), and
// the switches. What each app quiets, which numbers it turns into words
// and what its focus keeps is its own: it reads [AccessScope.of].

import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';

/// The six settings.
enum AccessSetting {
  lowStimulation('low_stimulation'),
  reduceMotion('reduce_motion'),
  largerText('larger_text'),
  readingType('reading_type'),
  hideCounts('hide_counts'),
  focusMode('focus_mode');

  const AccessSetting(this.stored);

  /// Its stored name, after the app's own prefix.
  final String stored;

  /// The key an app keeps it under (`wellness.low_stimulation`).
  String key(String app) => '$app.$stored';

  /// What the switch says.
  Msg get label => switch (this) {
    lowStimulation => AccessText.lowStimulation,
    reduceMotion => AccessText.reduceMotion,
    largerText => AccessText.largerText,
    readingType => AccessText.readingType,
    hideCounts => AccessText.hideCounts,
    focusMode => AccessText.focusMode,
  };
}

/// The member's choices on this device; all off by default.
@immutable
class AccessSettings {
  const AccessSettings([this.on = const {}]);

  /// From kept values (`'on'` or absent), as [AccessSetting.key] names them.
  factory AccessSettings.fromStored(String? Function(String key) read, String app) =>
      AccessSettings({
        for (final s in AccessSetting.values)
          if (read(s.key(app)) == 'on') s,
      });

  final Set<AccessSetting> on;

  bool operator [](AccessSetting s) => on.contains(s);
  bool get lowStimulation => this[AccessSetting.lowStimulation];
  bool get reduceMotion => this[AccessSetting.reduceMotion];
  bool get largerText => this[AccessSetting.largerText];
  bool get readingType => this[AccessSetting.readingType];
  bool get hideCounts => this[AccessSetting.hideCounts];
  bool get focusMode => this[AccessSetting.focusMode];

  AccessSettings with_(AccessSetting s, bool value) =>
      AccessSettings(value ? {...on, s} : ({...on}..remove(s)));

  @override
  bool operator ==(Object other) =>
      other is AccessSettings && other.on.length == on.length && other.on.containsAll(on);

  @override
  int get hashCode => Object.hashAllUnordered(on);
}

/// Makes the settings readable from any screen.
class AccessScope extends InheritedWidget {
  const AccessScope({super.key, required this.settings, required super.child});
  final AccessSettings settings;

  /// The settings in force; all off where none are given.
  static AccessSettings of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AccessScope>()?.settings ?? const AccessSettings();

  @override
  bool updateShouldNotify(AccessScope old) => old.settings != settings;
}

/// The device's text scale, one step larger on top (larger text): it
/// composes with the device's own size instead of replacing it.
class LargerTextScaler extends TextScaler {
  const LargerTextScaler(this.base);
  final TextScaler base;

  /// The extra step.
  static const extra = 1.25;

  @override
  double scale(double fontSize) => base.scale(fontSize) * extra;

  @override
  TextScaler clamp({double minScaleFactor = 0, double maxScaleFactor = double.infinity}) =>
      LargerTextScaler(
        base.clamp(minScaleFactor: minScaleFactor / extra, maxScaleFactor: maxScaleFactor / extra),
      );

  @override
  double get textScaleFactor => base.scale(1) * extra;
}

/// The device's media with the settings applied: larger text, and reduce
/// motion joined to the device's own (either one stills the app).
MediaQueryData applyAccess(MediaQueryData data, AccessSettings s) {
  var out = data;
  if (s.largerText) out = out.copyWith(textScaler: LargerTextScaler(data.textScaler));
  if (s.reduceMotion || data.disableAnimations) out = out.copyWith(disableAnimations: true);
  return out;
}

/// Reading-friendly type: the face stays (no other reading face is
/// bundled) but every style gains room, taller lines and wider letters.
TextTheme readingTextTheme(TextTheme base) {
  TextStyle? loose(TextStyle? s) => s?.copyWith(
    height: ((s.height ?? 1.4) * 1.15).clamp(1.2, 2.0),
    letterSpacing: (s.letterSpacing ?? 0) + 0.2,
  );
  return base.copyWith(
    displayLarge: loose(base.displayLarge),
    displayMedium: loose(base.displayMedium),
    displaySmall: loose(base.displaySmall),
    headlineLarge: loose(base.headlineLarge),
    headlineMedium: loose(base.headlineMedium),
    headlineSmall: loose(base.headlineSmall),
    titleLarge: loose(base.titleLarge),
    titleMedium: loose(base.titleMedium),
    titleSmall: loose(base.titleSmall),
    bodyLarge: loose(base.bodyLarge),
    bodyMedium: loose(base.bodyMedium),
    bodySmall: loose(base.bodySmall),
    labelLarge: loose(base.labelLarge),
    labelMedium: loose(base.labelMedium),
    labelSmall: loose(base.labelSmall),
  );
}

/// A theme with reading-friendly type when it is on.
ThemeData accessTheme(ThemeData base, AccessSettings s) =>
    s.readingType ? base.copyWith(textTheme: readingTextTheme(base.textTheme)) : base;

/// The switches, one per setting, each with what it does in this app.
class AccessPanel extends StatelessWidget {
  const AccessPanel({
    super.key,
    required this.settings,
    required this.hints,
    required this.onChanged,
  });

  final AccessSettings settings;

  /// What each setting does in this app, in its words.
  final Map<AccessSetting, Msg> hints;
  final void Function(AccessSetting setting, bool on) onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final s in AccessSetting.values)
        SwitchListTile.adaptive(
          key: ValueKey('access-${s.stored}'),
          contentPadding: EdgeInsets.zero,
          title: Text(context.t(s.label)),
          subtitle: hints[s] == null ? null : Text(context.t(hints[s]!)),
          value: settings[s],
          onChanged: (on) => onChanged(s, on),
        ),
    ],
  );
}
