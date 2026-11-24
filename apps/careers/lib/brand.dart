// Careers opens its places the way Wellness does (the founder's direction,
// 2026-11-24): the mark ringed in gold with the product's name in Lora and
// its line in gold capitals, the light-or-dark switch; a welcome by the hour;
// a warm panel for Claire; and a clear end with one way on, never an
// endless list. Colours are the shared palette's (ADR-0017), the title face
// HR's and Wellness's Lora.

import 'package:dutiva_design/hr.dart';
import 'package:dutiva_l10n/careers.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'ui.dart';

/// Where the person's day is, from the local clock only (Wellness's
/// `dayPhase`): morning 5-12, afternoon 12-17, evening 17-22, else night.
Msg greeting(DateTime now) => switch (now.hour) {
  >= 5 && < 12 => CareersCommon.morning,
  >= 12 && < 17 => CareersCommon.afternoon,
  >= 17 && < 22 => CareersCommon.evening,
  _ => CareersCommon.night,
};

/// The header at the top of the board: the mark, the name, the line, the
/// theme switch and the way to the profile.
class BrandHeader extends StatelessWidget {
  const BrandHeader({super.key, required this.prefs, this.onProfile});
  final Prefs prefs;
  final VoidCallback? onProfile;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Row(
      key: const ValueKey('brand'),
      children: [
        ExcludeSemantics(
          child: Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: t.gold, width: 1.5),
            ),
            child: Icon(LucideIcons.briefcaseBusiness, size: 20, color: t.signal),
          ),
        ),
        const SizedBox(width: Space.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  context.t(CareersCommon.appName),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: hrDisplay(color: t.text1),
                ),
              ),
              Text(
                context.t(CareersCommon.tagline).toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: t.gold,
                  fontSize: TypeScale.label,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.6,
                ),
              ),
            ],
          ),
        ),
        IconButton.outlined(
          key: const ValueKey('theme-switch'),
          tooltip: context.t(CareersCommon.switchTheme),
          onPressed: () {
            Feel.selection();
            prefs.setThemeMode(dark ? ThemeMode.light : ThemeMode.dark);
          },
          icon: Icon(dark ? LucideIcons.sun : LucideIcons.moon, size: 18),
        ),
        if (onProfile != null) ...[
          const SizedBox(width: Space.xs),
          IconButton.filled(
            key: const ValueKey('brand-profile'),
            tooltip: context.t(CareersCommon.profile),
            onPressed: onProfile,
            icon: const Icon(LucideIcons.userRound, size: 18),
          ),
        ],
      ],
    );
  }
}

/// The welcome: the hour's greeting with the person's first name, and a
/// line that takes the hurry out.
class Welcome extends StatelessWidget {
  const Welcome({super.key, required this.now, this.name});
  final DateTime now;
  final String? name;

  @override
  Widget build(BuildContext context) {
    final first = name?.trim().split(RegExp(r'\s+')).first ?? '';
    final hello = context.t(greeting(now));
    return Column(
      key: const ValueKey('welcome'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          first.isEmpty ? hello : '$hello, $first',
          style: hrDisplay(size: TypeScale.heroSmall, color: DutivaTokens.of(context).text1),
        ),
        const SizedBox(height: Space.xs),
        Quiet(context.t(CareersCommon.welcomeLine)),
      ],
    );
  }
}

/// A warm panel (gold's soft fill), for a moment of care: Claire's corner.
class WarmPanel extends StatelessWidget {
  const WarmPanel({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, Space.sm),
      decoration: BoxDecoration(
        color: t.goldSoft.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(Radii.panel),
        border: Border.all(color: t.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
    );
  }
}

/// A clear end to a list: nothing more waits, with one way on.
class CaughtUp extends StatelessWidget {
  const CaughtUp({super.key, this.onward});
  final Widget? onward;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return Padding(
      key: const ValueKey('caught-up'),
      padding: const EdgeInsets.only(top: Space.lg),
      child: CareersCard(
        children: [
          Icon(LucideIcons.leaf, size: 20, color: t.signal),
          const SizedBox(height: Space.sm),
          Semantics(
            header: true,
            child: Text(
              context.t(CareersCommon.caughtUp),
              textAlign: TextAlign.center,
              style: hrDisplay(size: TypeScale.bodyLarge, color: t.text1),
            ),
          ),
          const SizedBox(height: Space.xs),
          Text(
            context.t(CareersCommon.caughtUpBody),
            textAlign: TextAlign.center,
            style: TextStyle(color: t.text2),
          ),
          if (onward != null) ...[const SizedBox(height: Space.md), onward!],
        ],
      ),
    );
  }
}

/// The standing line at the bottom of the board.
class Disclaimer extends StatelessWidget {
  const Disclaimer({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Space.xl),
    child: Text(
      context.t(CareersCommon.disclaimer),
      style: TextStyle(
        color: DutivaTokens.of(context).text3,
        fontSize: TypeScale.label,
        height: 1.6,
      ),
    ),
  );
}
