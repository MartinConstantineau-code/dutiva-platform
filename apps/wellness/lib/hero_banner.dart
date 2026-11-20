// Home's banner, built to its replication spec (ADR-0010, decision 4):
// the watercolour filling the banner, a scrim rising from the bottom edge
// under the words, the dateline with its gold rule, the two-run headline,
// the sub-line on wide windows only, and a thin gold frame inset from the
// edges, drawn over everything. Nothing here is tappable or moves.
//
// The sizes are the prototype's: 252 high with the sub-line from the wide
// breakpoint, 172 high without it on a phone. The banner grows past that
// when the words need more room (French, large text), never clips them.
// Its type sizes are tokens (`WellnessTypeScale.hero*`); the geometry
// (heights, insets, the rule) stays here, the replica spec's own.
// Dark keeps the app's moss green behind the image and in the scrim, not
// the prototype's navy (the founder's direction, 2026-11-19).

import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';

import 'settings.dart';
import 'strings.dart';

class HeroBanner extends StatelessWidget {
  const HeroBanner({super.key, required this.name, required this.today});

  /// The member's first name, or null to welcome them without one.
  final String? name;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final quiet = PrefsScope.maybeOf(context)?.lowStimulation ?? false;
    final phone = MediaQuery.sizeOf(context).width < wellnessWideBreakpoint;
    final gold = quiet ? t.heroGoldQuiet : t.heroGold;
    final shadow = [
      Shadow(
        color: t.heroGround.withValues(alpha: 0.55),
        offset: const Offset(0, 1),
        blurRadius: 14,
      ),
    ];
    // The date as the device's language writes it, without the year.
    final date = MaterialLocalizations.of(context)
        .formatFullDate(today)
        .replaceFirst(RegExp(r',?\s*\d{4}$'), '');
    final hello = switch (name) {
      final n? => context.tf(S.welcomeBack, {'name': n}),
      null => context.t(S.welcomeBackPlain),
    };
    final headSize = phone ? WellnessTypeScale.heroHeadlinePhone : WellnessTypeScale.heroHeadline;
    final dateSize = phone ? WellnessTypeScale.heroDatePhone : WellnessTypeScale.heroDate;

    Widget art = Image.asset(
      'assets/art/home_hills.webp',
      fit: BoxFit.cover,
      semanticLabel: context.t(S.heroArtAlt),
    );
    if (quiet) {
      // Low stimulation: the painting stays, quieter.
      art = Opacity(
        opacity: 0.75,
        child: ColorFiltered(
          colorFilter: const ColorFilter.matrix(<double>[
            0.6457,
            0.3218,
            0.0325,
            0,
            0,
            0.0957,
            0.8718,
            0.0325,
            0,
            0,
            0.0957,
            0.3218,
            0.5825,
            0,
            0,
            0,
            0,
            0,
            1,
            0,
          ]),
          child: art,
        ),
      );
    }

    final words = Container(
      width: double.infinity,
      padding: phone
          ? const EdgeInsets.fromLTRB(18, 24, 18, 15)
          : const EdgeInsets.fromLTRB(24, 44, 24, 20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [
            t.heroGround.withValues(alpha: 0.88),
            t.heroGround.withValues(alpha: 0.36),
            t.heroGround.withValues(alpha: 0.06),
            t.heroGround.withValues(alpha: 0),
          ],
          stops: const [0, 0.52, 0.8, 1],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  date.toUpperCase(),
                  key: const ValueKey('home-date'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: t.heroText2,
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
            // 22ch on wide windows; the banner's width on a phone.
            constraints: BoxConstraints(maxWidth: phone ? double.infinity : headSize * 12.1),
            child: Semantics(
              header: true,
              child: Text.rich(
                key: const ValueKey('home-hello'),
                TextSpan(
                  style: wellnessDisplay(
                    size: headSize,
                    color: t.heroText,
                  ).copyWith(letterSpacing: headSize * -0.015, shadows: shadow),
                  children: [
                    TextSpan(text: '$hello '),
                    TextSpan(
                      text: context.t(S.goGently),
                      style: TextStyle(color: t.heroAccent, fontStyle: FontStyle.italic),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (!phone) ...[
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Text(
                context.t(S.welcomeLine),
                key: const ValueKey('home-line'),
                style: TextStyle(
                  color: t.heroText2,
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
      key: const ValueKey('home-welcome'),
      clipBehavior: Clip.antiAlias,
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(WellnessRadii.hero),
        border: Border.all(color: t.border),
      ),
      decoration: BoxDecoration(
        color: t.heroTop,
        borderRadius: BorderRadius.circular(WellnessRadii.hero),
        boxShadow: [
          BoxShadow(
            color: t.shadow.withValues(alpha: 0.05),
            offset: const Offset(0, 2),
            blurRadius: 4,
          ),
          BoxShadow(
            color: t.shadow.withValues(alpha: 0.3),
            offset: const Offset(0, 26),
            blurRadius: 52,
            spreadRadius: -26,
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned.fill(child: art),
          Container(
            constraints: BoxConstraints(minHeight: phone ? 172 : 252),
            alignment: Alignment.bottomCenter,
            child: words,
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: Padding(
                padding: EdgeInsets.all(phone ? 7 : 10),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: quiet ? gold.withValues(alpha: 0.5) : t.heroFrame),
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
