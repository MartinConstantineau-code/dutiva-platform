// Numeric measures that respect cognitive accessibility (ADR-0038): every
// proportional number carries its explicit label, its digits and a simple
// visual measure. Colour never carries the meaning alone, and [detail] gives
// the plain-language reading where a percentage needs one.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:material_ui/material_ui.dart';

/// One proportional measure: [label], [value] and a calm horizontal bar for
/// [fraction] (0 to 1). Use it for percentages, scores and progress through a
/// bounded whole; never for an indeterminate loading spinner.
class MeasureBar extends StatelessWidget {
  const MeasureBar({
    super.key,
    required this.label,
    required this.value,
    required this.fraction,
    this.detail,
    this.minHeight = 6,
  });

  /// What is measured, in words.
  final String label;

  /// The measure's exact written value (`24 %`, `72 / 100`).
  final String value;

  /// The bar's fill, clamped to 0…1.
  final double fraction;

  /// A plain-language reading or unit explanation, where one helps.
  final String? detail;

  /// The bar's height. Six pixels is the quiet default.
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final semantics = [label, value, ?detail].join(', ');
    return Semantics(
      label: semantics,
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
                const SizedBox(width: Space.md),
                Text(
                  value,
                  textAlign: TextAlign.end,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.xs),
            ClipRRect(
              borderRadius: BorderRadius.circular(Radii.pill),
              child: LinearProgressIndicator(
                value: fraction.isFinite ? fraction.clamp(0.0, 1.0).toDouble() : 0.0,
                minHeight: minHeight,
                color: scheme.primary,
                backgroundColor: scheme.primary.withValues(alpha: 0.18),
              ),
            ),
            if (detail case final d?) ...[
              const SizedBox(height: Space.xs),
              Text(d, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
            ],
          ],
        ),
      ),
    );
  }
}
