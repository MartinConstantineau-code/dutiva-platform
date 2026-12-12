/// A date the person types or picks, every app's (the desktop audit,
/// 2026-11-30): typed as `YYYY-MM-DD` on a keyboard, picked from the
/// platform's calendar with the button, and read back in words under the
/// field. The value stays `YYYY-MM-DD`, which the core checks.
library;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'motion.dart';

/// The words a [DateInput] needs, in the person's language.
class DateInputText {
  const DateInputText({
    required this.hint,
    required this.pick,
    required this.clear,
    required this.invalid,
  });

  /// The format to type: `YYYY-MM-DD` / `AAAA-MM-JJ`.
  final String hint;

  /// The calendar button's name.
  final String pick;

  /// The clear button's name.
  final String clear;

  /// Said under a date that is not one.
  final String invalid;
}

/// `YYYY-MM-DD` as a date, or null when it is not a real one.
DateTime? parseIsoDay(String text) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(text.trim());
  if (m == null) return null;
  final y = int.parse(m.group(1)!);
  final mo = int.parse(m.group(2)!);
  final d = int.parse(m.group(3)!);
  final date = DateTime(y, mo, d);
  if (date.year != y || date.month != mo || date.day != d) return null;
  return date;
}

/// [date] as `YYYY-MM-DD`.
String isoDay(DateTime date) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${date.year.toString().padLeft(4, '0')}-${two(date.month)}-${two(date.day)}';
}

class DateInput extends StatefulWidget {
  const DateInput({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    required this.text,
    this.readable,
    this.enabled = true,
    this.first,
    this.last,
    this.fieldKey,
    this.onValidityChanged,
    this.resetKey,
  });

  final String label;

  /// `YYYY-MM-DD`, or null for none.
  final String? value;

  /// A real date, or null when the field no longer holds one. A visible
  /// invalid date therefore never leaves a hidden valid one in the parent.
  final ValueChanged<String?> onChanged;

  /// The visible error state: true while a complete invalid date is shown.
  /// Empty text is not judged here, since whether a date is required belongs
  /// to the form.
  final ValueChanged<bool>? onValidityChanged;

  /// Change this to replace or clear the typed text from outside even when
  /// the ISO value itself has not changed (for example resetting a form back
  /// to null while invalid text is visible).
  final Object? resetKey;
  final DateInputText text;

  /// The date in words for the line under the field (`Nov 30, 2026`).
  final String Function(String iso)? readable;
  final bool enabled;
  final DateTime? first;
  final DateTime? last;

  /// The text field's own key, for tests.
  final Key? fieldKey;

  @override
  State<DateInput> createState() => _DateInputState();
}

class _DateInputState extends State<DateInput> {
  late final _field = TextEditingController(text: widget.value ?? '');
  bool _wrong = false;
  bool _expectNullEcho = false;

  @override
  void didUpdateWidget(DateInput old) {
    super.didUpdateWidget(old);
    final v = widget.value ?? '';
    if (widget.resetKey != old.resetKey) {
      _replace(v);
      return;
    }
    if (v != (old.value ?? '')) {
      // A null immediately caused by this field's own invalid text must not
      // erase what the person is typing. Any other parent change owns it.
      final echo = v.isEmpty && _expectNullEcho;
      _expectNullEcho = false;
      if (!echo) _replace(v);
    }
  }

  void _replace(String value) {
    _field.text = value;
    // A controlled reset happens while the parent is rebuilding this field;
    // its validity state reaches it after that build, never inside it.
    _setWrong(false, defer: true);
  }

  void _setWrong(bool wrong, {bool defer = false}) {
    if (_wrong == wrong) return;
    _wrong = wrong;
    void report() => widget.onValidityChanged?.call(wrong);
    if (!defer) {
      report();
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _wrong == wrong) report();
    });
  }

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _typed(String s) {
    final t = s.trim();
    if (t.isEmpty) {
      _expectNullEcho = false;
      setState(() => _setWrong(false));
      widget.onChanged(null);
      return;
    }
    final date = parseIsoDay(t);
    // Wrong only once it is the length of a date; half typed is not wrong.
    // Even a half-edited value is no longer the old valid date, though, so
    // the parent's committed value must not keep it.
    final wrong = date == null && t.length >= 10;
    setState(() => _setWrong(wrong));
    if (date != null) {
      _expectNullEcho = false;
      widget.onChanged(isoDay(date));
    } else if (widget.value != null) {
      _expectNullEcho = true;
      widget.onChanged(null);
    }
  }

  Future<void> _pick() async {
    final now = DateTime.now();
    final first = widget.first ?? DateTime(1950);
    final last = widget.last ?? DateTime(now.year + 10);
    var initial = parseIsoDay(_field.text) ?? now;
    if (initial.isBefore(first)) initial = first;
    if (initial.isAfter(last)) initial = last;
    final picked = await showAccessibleDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
    );
    if (picked == null || !mounted) return;
    final iso = isoDay(picked);
    _field.text = iso;
    _expectNullEcho = false;
    setState(() => _setWrong(false));
    widget.onChanged(iso);
  }

  @override
  Widget build(BuildContext context) {
    final value = parseIsoDay(_field.text) == null ? null : _field.text;
    final readable = value == null ? null : widget.readable?.call(value);
    return TextField(
      key: widget.fieldKey,
      controller: _field,
      enabled: widget.enabled,
      keyboardType: TextInputType.datetime,
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[0-9-]')),
        LengthLimitingTextInputFormatter(10),
      ],
      decoration: InputDecoration(
        labelText: widget.label,
        hintText: widget.text.hint,
        helperText: _wrong ? null : readable,
        errorText: _wrong ? widget.text.invalid : null,
        suffixIcon: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (value != null && widget.enabled)
              IconButton(
                tooltip: widget.text.clear,
                icon: const Icon(Icons.close),
                onPressed: () {
                  _field.clear();
                  _typed('');
                },
              ),
            IconButton(
              tooltip: widget.text.pick,
              icon: const Icon(Icons.calendar_today_outlined),
              onPressed: widget.enabled ? _pick : null,
            ),
          ],
        ),
      ),
      onChanged: _typed,
    );
  }
}
