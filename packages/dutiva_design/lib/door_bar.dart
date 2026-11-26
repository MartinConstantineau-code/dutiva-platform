/// The bar on every app's doors (signing in, naming the organization): the
/// product's mark and name, then the light-or-dark switch and the language
/// switch, as Careers and Wellness draw theirs. On the web the mark leads
/// back to the product's page on dutiva.ca. Each app provides it once, in
/// its `MaterialApp` builder, through [DoorBarScope]; its door pages show
/// it above their form.
library;

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

import 'dutiva_design.dart';

/// The products whose doors carry the bar, each with its mark in
/// `marks/` (drawn by `tool/brand_icons.py`, HR's the maple leaf).
enum DoorMark {
  hr,
  press,
  ops,
  sentinel;

  String get asset => 'packages/dutiva_design/marks/$name.png';
}

/// What the bar shows, its words already in the person's language.
class DoorBar extends StatelessWidget {
  const DoorBar({
    super.key,
    required this.mark,
    required this.name,
    required this.languageLabel,
    required this.languageTooltip,
    required this.onLanguage,
    required this.themeTooltip,
    required this.themeIcon,
    required this.onTheme,
    this.siteTooltip,
    this.onSite,
  });

  final DoorMark mark;

  /// The product's name, beside the mark on wide windows.
  final String name;
  final String languageLabel;
  final String languageTooltip;
  final VoidCallback onLanguage;
  final String themeTooltip;

  /// The icon for the theme the switch turns on (a sun on the dark theme).
  final Widget themeIcon;
  final VoidCallback onTheme;

  /// The way back to the site (the web only); null shows the mark alone.
  final String? siteTooltip;
  final VoidCallback? onSite;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 640;
    final brand = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: Image.asset(mark.asset, width: 36, height: 36),
        ),
        if (wide) ...[
          const SizedBox(width: 10),
          Text(
            name,
            style: TextStyle(
              color: t.text1,
              fontSize: TypeScale.body,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.4,
            ),
          ),
        ],
      ],
    );
    final onSite = this.onSite;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1120),
        child: SizedBox(
          height: 64,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: wide ? Space.xl : Space.lg),
            child: Row(
              children: [
                if (onSite != null)
                  Semantics(
                    link: true,
                    label: siteTooltip,
                    child: InkWell(
                      key: const ValueKey('door-site'),
                      borderRadius: BorderRadius.circular(Radii.control),
                      onTap: onSite,
                      child: ExcludeSemantics(child: brand),
                    ),
                  )
                else
                  Semantics(
                    label: name,
                    child: ExcludeSemantics(child: brand),
                  ),
                const Spacer(),
                IconButton.outlined(
                  key: const ValueKey('door-theme'),
                  tooltip: themeTooltip,
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    onTheme();
                  },
                  icon: themeIcon,
                ),
                const SizedBox(width: Space.xs),
                Tooltip(
                  message: languageTooltip,
                  child: OutlinedButton(
                    key: const ValueKey('door-language'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(horizontal: Space.md),
                    ),
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      onLanguage();
                    },
                    child: Text(
                      languageLabel,
                      style: const TextStyle(
                        fontSize: TypeScale.label,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Hands the doors their bar: each app puts one above its pages.
class DoorBarScope extends InheritedWidget {
  const DoorBarScope({super.key, required this.bar, required super.child});

  /// Builds the bar in the door's context (its language and theme).
  final WidgetBuilder bar;

  static DoorBarScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DoorBarScope>();

  @override
  bool updateShouldNotify(DoorBarScope old) => old.bar != bar;
}
