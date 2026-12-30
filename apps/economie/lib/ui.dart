// Small shared pieces for Économie's first shell. Product-specific layout
// stays thin; shared design and accessibility packages carry the system.

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_design/economie.dart';
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/economie.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// True on Apple platforms, where Cupertino controls are the native ones.
bool isCupertino(BuildContext context) =>
    const {TargetPlatform.iOS, TargetPlatform.macOS}.contains(Theme.of(context).platform);

/// Haptics, the way native apps use them.
abstract final class Feel {
  static void selection() => HapticFeedback.selectionClick();
  static void commit() => HapticFeedback.mediumImpact();
}

/// A plain page in the shared adaptive frame.
class EconomiePage extends StatelessWidget {
  const EconomiePage({
    super.key,
    required this.title,
    this.actions,
    this.footer,
    required this.children,
  });

  final Msg title;
  final List<Widget>? actions;
  final Widget? footer;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final bottom = isWideWindow(context) ? Space.xxl : minTarget * 2 + Space.lg;
    return DutivaPage(
      title: context.t(title),
      actions: actions,
      footer: footer,
      padding: EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, bottom),
      children: children,
    );
  }
}

/// Secondary words.
class Quiet extends StatelessWidget {
  const Quiet(this.text, {super.key, this.align});

  final String text;
  final TextAlign? align;

  @override
  Widget build(BuildContext context) => Text(
    text,
    textAlign: align,
    style: Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: EconomieTokens.of(context).text2),
  );
}

/// A calm card used for explanations and previews.
class EconomieCard extends StatelessWidget {
  const EconomieCard({super.key, required this.title, this.child, this.body});

  final String title;
  final String? body;
  final Widget? child;

  @override
  Widget build(BuildContext context) => Card.outlined(
    child: Padding(
      padding: const EdgeInsets.all(Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: TypeScale.title,
              fontWeight: FontWeight.w600,
              color: EconomieTokens.of(context).text1,
            ),
          ),
          if (body case final body?) ...[const SizedBox(height: Space.sm), Quiet(body)],
          if (child case final child?) ...[const SizedBox(height: Space.md), child],
        ],
      ),
    ),
  );
}

/// The controlled accent choices, shown as words plus the actual accent.
class PalettePicker extends StatelessWidget {
  const PalettePicker({super.key, required this.value, required this.onChanged});

  final EconomiePaletteChoice value;
  final ValueChanged<EconomiePaletteChoice> onChanged;

  static Msg name(EconomiePaletteChoice choice) => switch (choice) {
    EconomiePaletteChoice.forest => EconomieCommon.paletteForest,
    EconomiePaletteChoice.navy => EconomieCommon.paletteNavy,
    EconomiePaletteChoice.gold => EconomieCommon.paletteGold,
    EconomiePaletteChoice.clay => EconomieCommon.paletteClay,
  };

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: Space.sm,
    runSpacing: Space.sm,
    children: [
      for (final choice in EconomiePaletteChoice.values)
        ChoiceChip(
          key: ValueKey('palette-${choice.name}'),
          selected: choice == value,
          onSelected: (_) {
            Feel.selection();
            onChanged(choice);
          },
          avatar: DecoratedBox(
            decoration: BoxDecoration(
              color: economiePaletteTokens(choice, Theme.of(context).brightness).signal,
              shape: BoxShape.circle,
            ),
            child: const SizedBox(width: 14, height: 14),
          ),
          label: Text(context.t(name(choice))),
        ),
    ],
  );
}

String minorUnitsText(int minor) {
  final negative = minor < 0;
  final absolute = minor.abs();
  final whole = absolute ~/ 100;
  final fraction = (absolute % 100).toString().padLeft(2, '0');
  return '${negative ? '-' : ''}$whole.$fraction';
}

String moneyText(BuildContext context, int minor, String currency, {bool sensitive = true}) {
  final formatted = formatMoney(minorUnitsText(minor), currency, french: context.isFrench);
  return sensitive && AccessScope.of(context).hideCounts ? '•••' : formatted;
}

String sensitiveCount(BuildContext context, int count) =>
    AccessScope.of(context).hideCounts ? '•••' : '$count';

/// A sensitive-number hero, quieted to words when hide-counts access is on.
class AmountHero extends StatelessWidget {
  const AmountHero({super.key, required this.minor, required this.currency});

  final int minor;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final shown = moneyText(context, minor, currency);
    return Text(
      shown,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 42,
        fontWeight: FontWeight.w700,
        letterSpacing: -1,
        fontFeatures: const [FontFeature.tabularFigures()],
        color: EconomieTokens.of(context).text1,
      ),
    );
  }
}
