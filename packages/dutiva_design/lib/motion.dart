// Motion shared by every product's sheets, dialogs and fold-outs
// (ADR-0038): the platform's animation where motion is allowed, nothing
// where the member or the device asked for stillness. Flutter does not join
// these surfaces to `disableAnimations` on its own.

import 'dart:ui' show ImageFilter, PlatformDispatcher;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The app's Reduce Motion choice, joined with the device's. Apps assign
/// [MotionPreference.reducedMotion] when their preferences load; the
/// device's setting applies whether or not they do.
abstract final class MotionPreference {
  static bool Function()? reducedMotion;

  static bool get isReduced =>
      (reducedMotion?.call() ?? false) ||
      PlatformDispatcher.instance.accessibilityFeatures.disableAnimations;
}

/// Reduced motion here: the app's or device's setting, or this widget
/// tree's media override. [MotionPreference] alone misses a test or embedded
/// tree override; the media override alone misses the app's own setting.
bool reducedMotionHere(BuildContext context) =>
    MotionPreference.isReduced || (MediaQuery.maybeDisableAnimationsOf(context) ?? false);

/// The animation a sheet, dialog or fold-out runs under reduced motion:
/// none. Null elsewhere, so the platform's own motion still applies.
AnimationStyle? motionStyle(BuildContext context) =>
    reducedMotionHere(context) ? AnimationStyle.noAnimation : null;

/// [duration], or none when reduced motion is on, for an implicit animation
/// that has no `AnimationStyle` parameter.
Duration motionDuration(BuildContext context, Duration duration) =>
    reducedMotionHere(context) ? Duration.zero : duration;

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
  SelectableDayPredicate? selectableDayPredicate,
  String? helpText,
  String? cancelText,
  String? confirmText,
  Locale? locale,
  bool barrierDismissible = true,
  Color? barrierColor,
  String? barrierLabel,
  bool useRootNavigator = true,
  RouteSettings? routeSettings,
  TextDirection? textDirection,
  TransitionBuilder? builder,
  DatePickerMode initialDatePickerMode = DatePickerMode.day,
  String? errorFormatText,
  String? errorInvalidText,
  String? fieldHintText,
  String? fieldLabelText,
  TextInputType? keyboardType,
  Offset? anchorPoint,
  ValueChanged<DatePickerEntryMode>? onDatePickerModeChange,
  Icon? switchToInputEntryModeIcon,
  Icon? switchToCalendarEntryModeIcon,
  CalendarDatePickerDayBuilder? dayBuilder,
  CalendarDatePickerWeekdayBuilder? weekdayBuilder,
  CalendarDelegate<DateTime> calendarDelegate = const GregorianCalendarDelegate(),
}) {
  initialDate = initialDate == null ? null : calendarDelegate.dateOnly(initialDate);
  firstDate = calendarDelegate.dateOnly(firstDate);
  lastDate = calendarDelegate.dateOnly(lastDate);
  assert(!lastDate.isBefore(firstDate), 'lastDate must be on or after firstDate');
  assert(
    initialDate == null || !initialDate.isBefore(firstDate),
    'initialDate must be on or after firstDate',
  );
  assert(
    initialDate == null || !initialDate.isAfter(lastDate),
    'initialDate must be on or before lastDate',
  );
  assert(
    selectableDayPredicate == null || initialDate == null || selectableDayPredicate(initialDate),
    'initialDate must satisfy selectableDayPredicate',
  );

  // Apple platforms get their own wheel where no Material-only behavior is
  // requested; anything richer keeps the complete Material picker rather
  // than silently dropping an option.
  final materialOnly =
      selectableDayPredicate != null ||
      initialEntryMode != DatePickerEntryMode.calendar ||
      initialDatePickerMode != DatePickerMode.day ||
      errorFormatText != null ||
      errorInvalidText != null ||
      fieldHintText != null ||
      fieldLabelText != null ||
      keyboardType != null ||
      onDatePickerModeChange != null ||
      switchToInputEntryModeIcon != null ||
      switchToCalendarEntryModeIcon != null ||
      dayBuilder != null ||
      weekdayBuilder != null ||
      calendarDelegate is! GregorianCalendarDelegate;
  final platform = Theme.of(context).platform;
  final apple = platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;
  if (apple && !materialOnly) {
    return _showCupertinoDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: lastDate,
      cancelText: cancelText,
      confirmText: confirmText,
      locale: locale,
      barrierDismissible: barrierDismissible,
      barrierColor: barrierColor,
      useRootNavigator: useRootNavigator,
      routeSettings: routeSettings,
      textDirection: textDirection,
      builder: builder,
      anchorPoint: anchorPoint,
    );
  }

  Widget dialog = DatePickerDialog(
    initialDate: initialDate,
    firstDate: firstDate,
    lastDate: lastDate,
    currentDate: currentDate,
    initialEntryMode: initialEntryMode,
    selectableDayPredicate: selectableDayPredicate,
    helpText: helpText,
    cancelText: cancelText,
    confirmText: confirmText,
    initialCalendarMode: initialDatePickerMode,
    errorFormatText: errorFormatText,
    errorInvalidText: errorInvalidText,
    fieldHintText: fieldHintText,
    fieldLabelText: fieldLabelText,
    keyboardType: keyboardType,
    onDatePickerModeChange: onDatePickerModeChange,
    switchToInputEntryModeIcon: switchToInputEntryModeIcon,
    switchToCalendarEntryModeIcon: switchToCalendarEntryModeIcon,
    dayBuilder: dayBuilder,
    weekdayBuilder: weekdayBuilder,
    calendarDelegate: calendarDelegate,
  );
  if (textDirection != null) dialog = Directionality(textDirection: textDirection, child: dialog);
  if (locale != null) {
    dialog = Localizations.override(context: context, locale: locale, child: dialog);
  }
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

Future<DateTime?> _showCupertinoDatePicker({
  required BuildContext context,
  required DateTime? initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
  required bool barrierDismissible,
  required bool useRootNavigator,
  String? cancelText,
  String? confirmText,
  Locale? locale,
  Color? barrierColor,
  RouteSettings? routeSettings,
  TextDirection? textDirection,
  TransitionBuilder? builder,
  Offset? anchorPoint,
}) {
  Widget sheet = _CupertinoDateSheet(
    initialDate: initialDate ?? DateTime.now(),
    firstDate: firstDate,
    lastDate: lastDate,
    cancelText: cancelText,
    confirmText: confirmText,
  );
  if (textDirection != null) sheet = Directionality(textDirection: textDirection, child: sheet);
  if (locale != null) {
    sheet = Localizations.override(context: context, locale: locale, child: sheet);
  }
  if (builder != null) sheet = builder(context, sheet);
  return showAccessibleCupertinoModalPopup<DateTime>(
    context: context,
    builder: (_) => sheet,
    barrierColor: barrierColor ?? kCupertinoModalBarrierColor,
    barrierDismissible: barrierDismissible,
    useRootNavigator: useRootNavigator,
    routeSettings: routeSettings,
    anchorPoint: anchorPoint,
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
  String? errorInvalidText,
  String? hourLabelText,
  String? minuteLabelText,
  RouteSettings? routeSettings,
  EntryModeChangeCallback? onEntryModeChanged,
  Offset? anchorPoint,
  Orientation? orientation,
  Icon? switchToInputEntryModeIcon,
  Icon? switchToTimerEntryModeIcon,
  bool emptyInitialInput = false,
}) {
  final platform = Theme.of(context).platform;
  final apple = platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;
  final materialOnly =
      initialEntryMode != TimePickerEntryMode.dial ||
      helpText != null ||
      errorInvalidText != null ||
      hourLabelText != null ||
      minuteLabelText != null ||
      onEntryModeChanged != null ||
      orientation != null ||
      switchToInputEntryModeIcon != null ||
      switchToTimerEntryModeIcon != null ||
      emptyInitialInput;
  if (apple && !materialOnly) {
    Widget sheet = _CupertinoTimeSheet(
      initialTime: initialTime,
      cancelText: cancelText,
      confirmText: confirmText,
    );
    if (builder != null) sheet = builder(context, sheet);
    return showAccessibleCupertinoModalPopup<TimeOfDay>(
      context: context,
      builder: (_) => sheet,
      barrierColor: barrierColor ?? kCupertinoModalBarrierColor,
      barrierDismissible: barrierDismissible,
      useRootNavigator: useRootNavigator,
      routeSettings: routeSettings,
      anchorPoint: anchorPoint,
    );
  }
  final dialog = TimePickerDialog(
    initialTime: initialTime,
    initialEntryMode: initialEntryMode,
    cancelText: cancelText,
    confirmText: confirmText,
    helpText: helpText,
    errorInvalidText: errorInvalidText,
    hourLabelText: hourLabelText,
    minuteLabelText: minuteLabelText,
    orientation: orientation,
    onEntryModeChanged: onEntryModeChanged,
    switchToInputEntryModeIcon: switchToInputEntryModeIcon,
    switchToTimerEntryModeIcon: switchToTimerEntryModeIcon,
    emptyInitialInput: emptyInitialInput,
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

/// The wheel sheet's component-internal geometry: enough for the wheel
/// and its cancel/confirm row without filling the phone. The padding is
/// the shared spacing scale's values, repeated numerically here because
/// this library is below the token barrel.
const cupertinoWheelSheetHeight = 324.0;
const cupertinoWheelButtonPadding = EdgeInsets.symmetric(horizontal: 16, vertical: 8);

class _CupertinoSheetBar extends StatelessWidget {
  const _CupertinoSheetBar({this.cancelText, this.confirmText, required this.confirm});

  final String? cancelText;
  final String? confirmText;
  final VoidCallback confirm;

  @override
  Widget build(BuildContext context) {
    final material = Localizations.of<MaterialLocalizations>(context, MaterialLocalizations);
    final cancel = cancelText ?? material?.cancelButtonLabel ?? 'Cancel';
    final ok = confirmText ?? material?.okButtonLabel ?? 'OK';
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        CupertinoButton(
          padding: cupertinoWheelButtonPadding,
          onPressed: () => Navigator.of(context).pop(),
          child: Text(cancel),
        ),
        CupertinoButton(
          padding: cupertinoWheelButtonPadding,
          onPressed: confirm,
          child: Text(ok, style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
      ],
    );
  }
}

class _CupertinoDateSheet extends StatefulWidget {
  const _CupertinoDateSheet({
    required this.initialDate,
    required this.firstDate,
    required this.lastDate,
    this.cancelText,
    this.confirmText,
  });

  final DateTime initialDate;
  final DateTime firstDate;
  final DateTime lastDate;
  final String? cancelText;
  final String? confirmText;

  @override
  State<_CupertinoDateSheet> createState() => _CupertinoDateSheetState();
}

class _CupertinoDateSheetState extends State<_CupertinoDateSheet> {
  late DateTime _selected = DateUtils.dateOnly(widget.initialDate);

  @override
  Widget build(BuildContext context) {
    return Container(
      height: cupertinoWheelSheetHeight,
      color: CupertinoColors.systemBackground.resolveFrom(context),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            _CupertinoSheetBar(
              cancelText: widget.cancelText,
              confirmText: widget.confirmText,
              confirm: () => Navigator.of(context).pop(_selected),
            ),
            Expanded(
              child: CupertinoDatePicker(
                mode: CupertinoDatePickerMode.date,
                initialDateTime: _selected,
                minimumDate: widget.firstDate,
                maximumDate: widget.lastDate,
                onDateTimeChanged: (value) => _selected = DateUtils.dateOnly(value),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CupertinoTimeSheet extends StatefulWidget {
  const _CupertinoTimeSheet({required this.initialTime, this.cancelText, this.confirmText});

  final TimeOfDay initialTime;
  final String? cancelText;
  final String? confirmText;

  @override
  State<_CupertinoTimeSheet> createState() => _CupertinoTimeSheetState();
}

class _CupertinoTimeSheetState extends State<_CupertinoTimeSheet> {
  late DateTime _selected = DateTime(
    2000,
    1,
    1,
    widget.initialTime.hour,
    widget.initialTime.minute,
  );

  @override
  Widget build(BuildContext context) {
    return Container(
      height: cupertinoWheelSheetHeight,
      color: CupertinoColors.systemBackground.resolveFrom(context),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            _CupertinoSheetBar(
              cancelText: widget.cancelText,
              confirmText: widget.confirmText,
              confirm: () =>
                  Navigator.of(context)
                      .pop(TimeOfDay(hour: _selected.hour, minute: _selected.minute)),
            ),
            Expanded(
              child: CupertinoDatePicker(
                mode: CupertinoDatePickerMode.time,
                initialDateTime: _selected,
                use24hFormat: MediaQuery.alwaysUse24HourFormatOf(context),
                minuteInterval: 1,
                onDateTimeChanged: (value) => _selected = value,
              ),
            ),
          ],
        ),
      ),
    );
  }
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
  if (!reducedMotionHere(context)) {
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
