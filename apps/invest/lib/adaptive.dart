// Native behaviour on each platform (AGENTS.md rule 8): dialogs, choices
// and haptics that look and feel like the device they run on. iOS and
// macOS get Cupertino; everything else gets Material 3.

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:dutiva_design/motion.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

export 'package:dutiva_design/motion.dart' show motionStyle;

/// True on Apple platforms, where Cupertino controls are the native ones.
bool isCupertino(BuildContext context) =>
    const {TargetPlatform.iOS, TargetPlatform.macOS}.contains(Theme.of(context).platform);

/// A yes/no question in the platform's own dialog. A [destructive] action
/// (sign out, cancel an entry) shows in red on iOS.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String body,
  required String confirmLabel,
  required String cancelLabel,
  bool destructive = false,
}) async {
  final ok = await showAdaptiveDialog<bool>(
    context: context,
    animationStyle: motionStyle(context),
    builder: (c) => AlertDialog.adaptive(
      title: Text(title),
      content: Text(body),
      actions: isCupertino(c)
          ? [
              CupertinoDialogAction(
                onPressed: () => Navigator.pop(c, false),
                child: Text(cancelLabel),
              ),
              CupertinoDialogAction(
                isDestructiveAction: destructive,
                isDefaultAction: !destructive,
                onPressed: () => Navigator.pop(c, true),
                child: Text(confirmLabel),
              ),
            ]
          : [
              TextButton(onPressed: () => Navigator.pop(c, false), child: Text(cancelLabel)),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(confirmLabel)),
            ],
    ),
  );
  return ok == true;
}

/// One choice among a few: a segmented control, sliding on iOS.
class AdaptiveChoice<T extends Object> extends StatelessWidget {
  const AdaptiveChoice({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  /// Each value and its label, in order.
  final Map<T, String> options;
  final T selected;

  /// Null disables the control.
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) {
    void pick(T v) {
      Feel.selection();
      onChanged?.call(v);
    }

    if (isCupertino(context)) {
      return CupertinoSlidingSegmentedControl<T>(
        groupValue: selected,
        onValueChanged: (v) {
          if (v != null && onChanged != null) pick(v);
        },
        children: {
          for (final MapEntry(key: v, value: label) in options.entries)
            v: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
              child: Text(label, textAlign: TextAlign.center),
            ),
        },
      );
    }
    return SegmentedButton<T>(
      segments: [
        for (final MapEntry(key: v, value: label) in options.entries)
          ButtonSegment(value: v, label: Text(label)),
      ],
      selected: {selected},
      onSelectionChanged: onChanged == null ? null : (s) => pick(s.first),
      showSelectedIcon: false,
    );
  }
}

/// Haptics, the way native apps use them: a tick for a choice, a firmer
/// tap when something is saved or sent.
abstract final class Feel {
  static void selection() => HapticFeedback.selectionClick();
  static void commit() => HapticFeedback.mediumImpact();
  static void warning() => HapticFeedback.heavyImpact();
}
