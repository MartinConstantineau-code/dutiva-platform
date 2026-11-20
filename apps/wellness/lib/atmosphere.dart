// The ambient light behind every member surface, as on the web (its
// `.atmosphere`): three soft pools of warm light on the page, like a room
// with a window. Still, not drifting: motion stays for content.

import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';

import 'settings.dart';
import 'strings.dart';

/// Where the member's day is, from the local clock only (the web's
/// `dayPhase`): morning 5-12, afternoon 12-17, evening 17-22, else night.
enum DayPhase { morning, afternoon, evening, night }

DayPhase dayPhase(DateTime now) => switch (now.hour) {
  >= 5 && < 12 => DayPhase.morning,
  >= 12 && < 17 => DayPhase.afternoon,
  >= 17 && < 22 => DayPhase.evening,
  _ => DayPhase.night,
};

/// The welcome for a phase.
Msg greeting(DayPhase phase) => switch (phase) {
  DayPhase.morning => WellnessCommon.morning,
  DayPhase.afternoon => WellnessCommon.afternoon,
  DayPhase.evening => WellnessCommon.evening,
  DayPhase.night => WellnessCommon.night,
};

class Atmosphere extends StatelessWidget {
  const Atmosphere({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    // Low stimulation (S5): the glow pools go quiet entirely — the page
    // keeps its background colour and nothing else. The setting is read
    // here, at the one place that draws the ambience, so every screen
    // that sits on it quiets together.
    if (PrefsScope.maybeOf(context)?.lowStimulation ?? false) {
      return DecoratedBox(
        decoration: BoxDecoration(color: t.bg),
        child: child,
      );
    }
    RadialGradient pool(Alignment at, Color c, double radius) =>
        RadialGradient(center: at, radius: radius, colors: [c, c.withValues(alpha: 0)]);
    return DecoratedBox(
      decoration: BoxDecoration(color: t.bg),
      child: DecoratedBox(
        decoration: BoxDecoration(gradient: pool(const Alignment(-0.76, -1.1), t.glow1, 0.9)),
        child: DecoratedBox(
          decoration: BoxDecoration(gradient: pool(const Alignment(0.9, -0.84), t.glow2, 0.8)),
          child: DecoratedBox(
            decoration: BoxDecoration(gradient: pool(const Alignment(0, 1.2), t.glow3, 1)),
            child: child,
          ),
        ),
      ),
    );
  }
}
