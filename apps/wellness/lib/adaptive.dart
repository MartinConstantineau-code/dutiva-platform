// Native behaviour on each platform (AGENTS.md rule 8), as in the Invest
// app: dialogs, choices and haptics that look and feel like the device
// they run on. iOS and macOS get Cupertino; everything else gets Material 3.
// And the one reading column every page keeps on a wide window.

import 'package:dutiva_design/frame.dart' show MarginWheel;
import 'package:dutiva_design/wellness.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

/// True on Apple platforms, where Cupertino controls are the native ones.
bool isCupertino(BuildContext context) =>
    const {TargetPlatform.iOS, TargetPlatform.macOS}.contains(Theme.of(context).platform);

/// A yes/no question in the platform's own dialog. A [destructive] action
/// (sign out) shows in red on iOS.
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
      actions: [
        adaptiveAction(c, onPressed: () => Navigator.pop(c, false), child: Text(cancelLabel)),
        adaptiveAction(
          c,
          primary: true,
          destructive: destructive,
          onPressed: () => Navigator.pop(c, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return ok == true;
}

/// One action of an `AlertDialog.adaptive`, in the platform's own form: a
/// Cupertino dialog action on iOS and macOS (the [primary] one bold, a
/// [destructive] one red), a text button elsewhere, filled when [primary].
Widget adaptiveAction(
  BuildContext context, {
  Key? key,
  required VoidCallback onPressed,
  required Widget child,
  bool primary = false,
  bool destructive = false,
}) {
  if (isCupertino(context)) {
    return CupertinoDialogAction(
      key: key,
      isDefaultAction: primary && !destructive,
      isDestructiveAction: destructive,
      onPressed: onPressed,
      child: child,
    );
  }
  return primary
      ? FilledButton(key: key, onPressed: onPressed, child: child)
      : TextButton(key: key, onPressed: onPressed, child: child);
}

/// A page's content in one reading column, centred: on a wide window,
/// a laptop or a desktop browser the width goes to margins, never to
/// longer lines (docs/specs/wellness-four-places.md, Wide windows). The
/// wheel over the margins scrolls the column too.
class ReadingColumn extends StatelessWidget {
  const ReadingColumn(this.child, {super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) => MarginWheel(
    child: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: wellnessReadingColumn),
        child: child,
      ),
    ),
  );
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
  final T? selected;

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
      selected: selected == null ? <T>{} : {selected as T},
      emptySelectionAllowed: selected == null,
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

/// The animation a sheet, a dialog or a fold-out runs: the platform's,
/// or none when motion is reduced (the system's setting or the app's own):
/// Flutter's sheets and dialogs don't ask on their own.
AnimationStyle? motionStyle(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context) ? AnimationStyle.noAnimation : null;
