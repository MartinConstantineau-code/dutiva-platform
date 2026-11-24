// Careers opens its places the way Wellness does (the founder's direction,
// 2026-11-24): the mark ringed in gold with the product's name in Lora and
// its line in gold capitals, the light-or-dark switch; a welcome by the hour;
// a warm panel for Claire; and a clear end with one way on, never an
// endless list. Colours are the shared palette's (ADR-0017), the title face
// HR's and Wellness's Lora.

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_design/hr.dart';
import 'package:dutiva_design/wellness.dart'
    show WellnessRadii, WellnessTokens, WellnessTypeScale, wellnessWideBreakpoint;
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

/// Careers' mark as Wellness draws its own on the sign-in: the briefcase
/// on the signal green, in a rounded tile.
class CareersMark extends StatelessWidget {
  const CareersMark({super.key, this.size = 36});
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: t.signal,
          borderRadius: BorderRadius.circular(WellnessRadii.mark),
        ),
        child: Icon(LucideIcons.briefcaseBusiness, size: size * 0.46, color: t.onFill),
      ),
    );
  }
}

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

/// The welcome, drawn as Wellness's Home banner (its replication spec,
/// ADR-0010, decision 4) without the painting, which is Wellness's own: a
/// dusk ground (navy in light, moss in dark) with a low gold light, the
/// dateline with its gold rule, the hour's greeting with the person's first
/// name and a gold italic run, the line under it on wide windows, and the
/// thin gold frame inset from the edges. Nothing here is tappable or moves.
class Welcome extends StatelessWidget {
  const Welcome({super.key, required this.now, this.name});
  final DateTime now;
  final String? name;

  @override
  Widget build(BuildContext context) {
    final w = WellnessTokens.of(context);
    final quiet = AccessScope.of(context).lowStimulation;
    final phone = MediaQuery.sizeOf(context).width < wellnessWideBreakpoint;
    final gold = quiet ? w.heroGoldQuiet : w.heroGold;
    final shadow = [
      Shadow(
        color: w.heroGround.withValues(alpha: 0.55),
        offset: const Offset(0, 1),
        blurRadius: 14,
      ),
    ];
    final first = name?.trim().split(RegExp(r'\s+')).first ?? '';
    final hello = context.t(greeting(now));
    // The date as the person's language writes it, without the year.
    final date = MaterialLocalizations.of(context)
        .formatFullDate(now)
        .replaceFirst(RegExp(r',?\s*\d{4}$'), '');
    final headSize = phone ? WellnessTypeScale.heroHeadlinePhone : WellnessTypeScale.heroHeadline;
    final dateSize = phone ? WellnessTypeScale.heroDatePhone : WellnessTypeScale.heroDate;

    final words = Padding(
      padding: phone
          ? const EdgeInsets.fromLTRB(18, 24, 18, 18)
          : const EdgeInsets.fromLTRB(24, 44, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  date.toUpperCase(),
                  key: const ValueKey('welcome-date'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: w.heroText2,
                    fontSize: dateSize,
                    fontWeight: FontWeight.w700,
                    letterSpacing: dateSize * 0.18,
                    shadows: shadow,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              ExcludeSemantics(
                child: Container(
                  width: 58,
                  height: 1,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [gold, gold.withValues(alpha: 0)]),
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: phone ? 6 : 8),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: phone ? double.infinity : headSize * 18),
            child: Semantics(
              header: true,
              child: Text.rich(
                key: const ValueKey('welcome-hello'),
                TextSpan(
                  style: hrDisplay(
                    size: headSize,
                    color: w.heroText,
                  ).copyWith(letterSpacing: headSize * -0.015, shadows: shadow),
                  children: [
                    TextSpan(text: first.isEmpty ? '$hello. ' : '$hello, $first. '),
                    TextSpan(
                      text: context.t(CareersCommon.heroAccent),
                      style: TextStyle(color: w.heroAccent, fontStyle: FontStyle.italic),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (!phone) ...[
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Text(
                context.t(CareersCommon.welcomeLine),
                style: TextStyle(
                  color: w.heroText2,
                  fontSize: WellnessTypeScale.heroLine,
                  height: 1.55,
                  shadows: shadow,
                ),
              ),
            ),
          ],
        ],
      ),
    );

    return Container(
      key: const ValueKey('welcome'),
      clipBehavior: Clip.antiAlias,
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(WellnessRadii.hero),
        border: Border.all(color: w.border),
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(WellnessRadii.hero),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [w.heroTop, w.heroGround],
        ),
        boxShadow: [
          BoxShadow(
            color: w.shadow.withValues(alpha: 0.05),
            offset: const Offset(0, 2),
            blurRadius: 4,
          ),
          if (!quiet)
            BoxShadow(
              color: w.shadow.withValues(alpha: 0.3),
              offset: const Offset(0, 26),
              blurRadius: 52,
              spreadRadius: -26,
            ),
        ],
      ),
      child: Stack(
        children: [
          // The low light: gold rising at the far edge, as a dusk sky holds
          // it. Gone under low stimulation.
          if (!quiet)
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0.85, 0.9),
                    radius: 1.1,
                    colors: [gold.withValues(alpha: 0.22), gold.withValues(alpha: 0)],
                  ),
                ),
              ),
            ),
          Container(
            constraints: BoxConstraints(minHeight: phone ? 172 : 252),
            alignment: Alignment.bottomLeft,
            child: words,
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: Padding(
                padding: EdgeInsets.all(phone ? 7 : 10),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: quiet ? gold.withValues(alpha: 0.5) : w.heroFrame),
                    borderRadius: BorderRadius.circular(
                      phone ? WellnessRadii.heroFramePhone : WellnessRadii.heroFrame,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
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
