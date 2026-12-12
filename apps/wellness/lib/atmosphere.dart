// The ambient light behind every member surface, as on the web (its
// `.atmosphere`): three soft pools of warm light on the page, like a room
// with a window. Still, not drifting: motion stays for content.

import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';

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
    // The founder stilled the ambient pools: every member surface keeps
    // the shared page colour. Low stimulation therefore needs no separate
    // visual branch here.
    return DecoratedBox(
      decoration: BoxDecoration(color: t.floor),
      child: child,
    );
  }
}
