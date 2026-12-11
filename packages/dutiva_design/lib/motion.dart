// Motion shared by every product's sheets, dialogs and fold-outs
// (ADR-0038): the platform's animation where motion is allowed, nothing
// where the member or the device asked for stillness. Flutter does not join
// these surfaces to `disableAnimations` on its own.

import 'dart:ui' show ImageFilter;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The animation a sheet, dialog or fold-out runs under reduced motion:
/// none. Null elsewhere, so the platform's own motion still applies.
AnimationStyle? motionStyle(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context) ? AnimationStyle.noAnimation : null;

/// [duration], or none when reduced motion is on, for an implicit animation
/// that has no `AnimationStyle` parameter.
Duration motionDuration(BuildContext context, Duration duration) =>
    MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;

/// Flutter's date picker, joined to the reduced-motion setting. The public
/// picker does not expose `showDialog`'s animation style, so the same public
/// dialog is shown here with [motionStyle].
Future<DateTime?> showAccessibleDatePicker({
  required BuildContext context,
  DateTime? initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
  DateTime? currentDate,
  DatePickerEntryMode initialEntryMode = DatePickerEntryMode.calendar,
  DatePickerMode initialDatePickerMode = DatePickerMode.day,
  String? helpText,
  String? cancelText,
  String? confirmText,
  bool barrierDismissible = true,
  Color? barrierColor,
  String? barrierLabel,
  bool useRootNavigator = true,
  RouteSettings? routeSettings,
  TransitionBuilder? builder,
  Offset? anchorPoint,
}) {
  initialDate = initialDate == null ? null : DateUtils.dateOnly(initialDate);
  firstDate = DateUtils.dateOnly(firstDate);
  lastDate = DateUtils.dateOnly(lastDate);
  assert(!lastDate.isBefore(firstDate), 'lastDate must be on or after firstDate');
  assert(
    initialDate == null || !initialDate.isBefore(firstDate),
    'initialDate must be on or after firstDate',
  );
  assert(
    initialDate == null || !initialDate.isAfter(lastDate),
    'initialDate must be on or before lastDate',
  );
  final dialog = DatePickerDialog(
    initialDate: initialDate,
    firstDate: firstDate,
    lastDate: lastDate,
    currentDate: currentDate,
    initialEntryMode: initialEntryMode,
    initialCalendarMode: initialDatePickerMode,
    helpText: helpText,
    cancelText: cancelText,
    confirmText: confirmText,
  );
  return showDialog<DateTime>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierColor: barrierColor,
    barrierLabel: barrierLabel,
    useRootNavigator: useRootNavigator,
    routeSettings: routeSettings,
    anchorPoint: anchorPoint,
    animationStyle: motionStyle(context),
    builder: (context) => builder == null ? dialog : builder(context, dialog),
  );
}

/// Flutter's time picker, joined to the reduced-motion setting in the same
/// way as [showAccessibleDatePicker].
Future<TimeOfDay?> showAccessibleTimePicker({
  required BuildContext context,
  required TimeOfDay initialTime,
  TransitionBuilder? builder,
  bool barrierDismissible = true,
  Color? barrierColor,
  String? barrierLabel,
  bool useRootNavigator = true,
  TimePickerEntryMode initialEntryMode = TimePickerEntryMode.dial,
  String? cancelText,
  String? confirmText,
  String? helpText,
  RouteSettings? routeSettings,
  Offset? anchorPoint,
}) {
  final dialog = TimePickerDialog(
    initialTime: initialTime,
    initialEntryMode: initialEntryMode,
    cancelText: cancelText,
    confirmText: confirmText,
    helpText: helpText,
  );
  return showDialog<TimeOfDay>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierColor: barrierColor,
    barrierLabel: barrierLabel,
    useRootNavigator: useRootNavigator,
    routeSettings: routeSettings,
    anchorPoint: anchorPoint,
    animationStyle: motionStyle(context),
    builder: (context) => builder == null ? dialog : builder(context, dialog),
  );
}

/// Cupertino's modal popup, with its bottom slide removed only when reduced
/// motion is on. The platform popup is used unchanged everywhere else.
Future<T?> showAccessibleCupertinoModalPopup<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  ImageFilter? filter,
  Color barrierColor = kCupertinoModalBarrierColor,
  bool barrierDismissible = true,
  bool useRootNavigator = true,
  bool semanticsDismissible = false,
  RouteSettings? routeSettings,
  Offset? anchorPoint,
  bool? requestFocus,
}) {
  if (!MediaQuery.disableAnimationsOf(context)) {
    return showCupertinoModalPopup<T>(
      context: context,
      builder: builder,
      filter: filter,
      barrierColor: barrierColor,
      barrierDismissible: barrierDismissible,
      useRootNavigator: useRootNavigator,
      semanticsDismissible: semanticsDismissible,
      routeSettings: routeSettings,
      anchorPoint: anchorPoint,
      requestFocus: requestFocus,
    );
  }
  return Navigator.of(context, rootNavigator: useRootNavigator).push(
    _StilledCupertinoModalPopupRoute<T>(
      builder: builder,
      filter: filter,
      barrierColor: CupertinoDynamicColor.resolve(barrierColor, context),
      barrierDismissible: barrierDismissible,
      semanticsDismissible: semanticsDismissible,
      settings: routeSettings,
      anchorPoint: anchorPoint,
      requestFocus: requestFocus,
    ),
  );
}

class _StilledCupertinoModalPopupRoute<T> extends CupertinoModalPopupRoute<T> {
  _StilledCupertinoModalPopupRoute({
    required super.builder,
    super.filter,
    super.barrierColor,
    super.barrierDismissible,
    super.settings,
    super.anchorPoint,
    super.requestFocus,
    super.semanticsDismissible,
  });

  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Simulation createSimulation({required bool forward}) => _ImmediateSimulation(forward ? 1.0 : 0.0);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}

class _ImmediateSimulation extends Simulation {
  _ImmediateSimulation(this.end);

  final double end;

  @override
  double x(double time) => end;

  @override
  double dx(double time) => 0;

  @override
  bool isDone(double time) => true;
}
