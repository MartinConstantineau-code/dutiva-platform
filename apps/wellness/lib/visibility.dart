// The per-entry visibility choice (S2d): who may read this check-in or
// journal page — one model, the same two states as a record item's Mira
// switch. "Just me" or "Mira may read" are real; "My listener" and "My
// circle" are shown disabled, never promised (listeners arrive Phase 3,
// rooms Phase 2), with the caption saying so. A radio-like choice:
// tapping the one already picked does nothing, and the unavailable
// audiences cannot be picked at all.

import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:material_ui/material_ui.dart';

import 'adaptive.dart';

class VisibilityChoice extends StatelessWidget {
  const VisibilityChoice({
    super.key,
    required this.miraReads,
    required this.onChanged,
    required this.keyPrefix,
  });

  /// True is "Mira may read"; false is "Just me".
  final bool miraReads;

  /// Called with the newly picked state; never for the one already
  /// picked, and never for the unavailable audiences.
  final void Function(bool miraReads) onChanged;

  /// Key prefix: `visibility` on the check-in, `entry-visibility-<id>`
  /// on a journal page.
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.t(WellnessToday.visibilityLabel),
          style: TextStyle(
            color: t.text3,
            fontSize: WellnessTypeScale.label,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: WellnessSpace.sm + 2),
        Wrap(
          spacing: WellnessSpace.sm,
          runSpacing: WellnessSpace.sm,
          children: [
            ChoiceChip(
              key: ValueKey('$keyPrefix-just-me'),
              label: Text(context.t(WellnessToday.visibilityJustMe)),
              selected: !miraReads,
              showCheckmark: false,
              onSelected: (on) {
                if (on) {
                  Feel.selection();
                  onChanged(false);
                }
              },
            ),
            ChoiceChip(
              key: ValueKey('$keyPrefix-mira'),
              label: Text(context.t(WellnessToday.visibilityMira)),
              selected: miraReads,
              showCheckmark: false,
              onSelected: (on) {
                if (on) {
                  Feel.selection();
                  onChanged(true);
                }
              },
            ),
            ChoiceChip(
              key: ValueKey('$keyPrefix-listener'),
              label: Text(context.t(WellnessToday.visibilityListener)),
              selected: false,
              showCheckmark: false,
              onSelected: null,
            ),
            ChoiceChip(
              key: ValueKey('$keyPrefix-circle'),
              label: Text(context.t(WellnessToday.visibilityCircle)),
              selected: false,
              showCheckmark: false,
              onSelected: null,
            ),
          ],
        ),
        const SizedBox(height: WellnessSpace.xs),
        Text(
          context.t(WellnessToday.visibilityUnavailable),
          style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label, height: 1.5),
        ),
      ],
    );
  }
}
