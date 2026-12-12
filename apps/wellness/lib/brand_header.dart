// The header the places share (ADR-0010).

import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'settings.dart';
import 'strings.dart';

/// The header (ADR-0010) at the top of Home and Journey: the leaf mark,
/// the product's name and its line in gold, then the light-or-dark switch
/// and the way to You. One widget, so the places open the same way.
class BrandHeader extends StatelessWidget {
  const BrandHeader({super.key, required this.onYou});
  final VoidCallback? onYou;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final prefs = PrefsScope.maybeOf(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Row(
      key: const ValueKey('home-brand'),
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
            child: Icon(LucideIcons.sprout, size: 20, color: t.signal),
          ),
        ),
        const SizedBox(width: WellnessSpace.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.t(S.brand),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: wellnessDisplay(color: t.text1),
              ),
              Text(
                context.t(S.tagline).toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: t.gold,
                  fontSize: WellnessTypeScale.tagline,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.6,
                ),
              ),
            ],
          ),
        ),
        if (prefs != null)
          IconButton.outlined(
            key: const ValueKey('home-theme'),
            tooltip: context.t(S.themeSwitch),
            onPressed: () {
              Feel.selection();
              prefs.setTheme(dark ? ThemeMode.light : ThemeMode.dark);
            },
            icon: Icon(dark ? LucideIcons.sun : LucideIcons.moon, size: 18),
          ),
        if (onYou != null) ...[
          const SizedBox(width: WellnessSpace.xs),
          IconButton.filled(
            key: const ValueKey('home-you'),
            tooltip: context.t(WellnessCommon.you),
            onPressed: onYou,
            icon: const Icon(LucideIcons.userRound, size: 18),
          ),
        ],
      ],
    );
  }
}

/// One of the paintings, as a banner: decoration only, rounded like a
/// card, and left out under low stimulation.
class ArtBanner extends StatelessWidget {
  const ArtBanner(
    this.asset, {
    super.key,
    this.aspect = 16 / 9,
    this.height,
    this.alignment = Alignment.center,
  });
  final String asset;
  final double aspect;

  /// A fixed height, where the banner must not grow with the width.
  final double? height;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    if (PrefsScope.maybeOf(context)?.lowStimulation ?? false) return const SizedBox.shrink();
    final tint = WellnessTokens.of(context).artTint;
    // The paintings are on cream paper: in the dark theme they are toned
    // (the paper becomes a dusk sage), never a bright slab on the page.
    // White, the light theme's tint, leaves them as painted (and costs no
    // filter layer).
    Widget art = Image.asset(
      asset,
      excludeFromSemantics: true,
      fit: BoxFit.cover,
      alignment: alignment,
      color: tint.toARGB32() == 0xFFFFFFFF ? null : tint,
      colorBlendMode: BlendMode.multiply,
    );
    art = height == null
        ? AspectRatio(aspectRatio: aspect, child: art)
        : SizedBox(height: height, width: double.infinity, child: art);
    return ExcludeSemantics(
      child: ClipRRect(borderRadius: BorderRadius.circular(WellnessRadii.panel), child: art),
    );
  }
}
