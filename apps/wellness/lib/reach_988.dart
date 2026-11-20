// 9-8-8, wherever the app names it, is a way to reach the line: a tap
// offers to call or text it, as the crisis card does, or, where this
// device can't place a call (a tablet, a laptop), says how else to reach
// it. Used under Mira's conversation, on the hard-day card, under a pause
// and at the foot of the library and the knowledge centre.

import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import 'adaptive.dart';

/// "9-8-8" as the strings write it, with plain or non-breaking hyphens.
final _number = RegExp('9[-‑]8[-‑]8');

/// [text] with each "9-8-8" in it a link to the line.
class Text988 extends StatefulWidget {
  const Text988(this.text, {super.key, required this.style, this.textAlign});
  final String text;
  final TextStyle style;
  final TextAlign? textAlign;

  @override
  State<Text988> createState() => _Text988State();
}

class _Text988State extends State<Text988> {
  late final _tap = TapGestureRecognizer()..onTap = () => reach988(context);
  bool _focused = false;

  @override
  void dispose() {
    _tap.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final spans = <InlineSpan>[];
    var at = 0;
    for (final m in _number.allMatches(widget.text)) {
      spans
        ..add(TextSpan(text: widget.text.substring(at, m.start)))
        ..add(
          TextSpan(
            text: m[0],
            recognizer: _tap,
            mouseCursor: SystemMouseCursors.click,
            style: TextStyle(
              color: t.accentStrong,
              fontWeight: FontWeight.w600,
              decoration: TextDecoration.underline,
              decorationColor: t.accentStrong,
            ),
          ),
        );
      at = m.end;
    }
    spans.add(TextSpan(text: widget.text.substring(at)));
    final text = Text.rich(
      TextSpan(style: widget.style, children: spans),
      textAlign: widget.textAlign,
    );
    if (spans.length == 1) return text;
    // A keyboard reaches the number too: the line is one stop, Enter or
    // Space opens the same choices a tap does, and focus draws a ring.
    return FocusableActionDetector(
      mouseCursor: MouseCursor.defer,
      onShowFocusHighlight: (on) => setState(() => _focused = on),
      actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => reach988(context))},
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(WellnessRadii.control),
          border: Border.all(color: _focused ? t.accentStrong : const Color(0x00000000), width: 2),
        ),
        child: text,
      ),
    );
  }
}

/// Call or text 9-8-8, as the crisis card offers; a device that can't
/// place calls hears how to reach the line instead.
Future<void> reach988(BuildContext context) async {
  Feel.selection();
  bool canDial;
  try {
    canDial = await canLaunchUrl(Uri(scheme: 'tel', path: '988'));
  } on Object {
    canDial = false;
  }
  if (!context.mounted) return;
  final t = WellnessTokens.of(context);
  await showModalBottomSheet<void>(
    context: context,
    sheetAnimationStyle: motionStyle(context),
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(WellnessSpace.xl, 0, WellnessSpace.xl, WellnessSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (canDial) ...[
              FilledButton.icon(
                key: const ValueKey('sheet-call-988'),
                onPressed: () {
                  Feel.commit();
                  Navigator.pop(sheet);
                  launch988(context, 'tel');
                },
                icon: const Icon(LucideIcons.phone, size: 16),
                label: Text(context.t(WellnessCommunity.call988)),
              ),
              const SizedBox(height: WellnessSpace.sm),
              FilledButton.tonalIcon(
                key: const ValueKey('sheet-text-988'),
                onPressed: () {
                  Feel.selection();
                  Navigator.pop(sheet);
                  launch988(context, 'sms');
                },
                icon: const Icon(LucideIcons.messageSquare, size: 16),
                label: Text(context.t(WellnessMira.crisisText)),
              ),
            ] else
              Text(
                context.t(WellnessMira.crisisNoPhone),
                key: const ValueKey('sheet-nophone-988'),
                style: TextStyle(color: t.text2, height: 1.6),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Opens the phone or messages app on 9-8-8 (`scheme` 'tel' or 'sms').
/// A device that refuses (no messages app, a blocked launch) says how
/// else to reach the line instead of doing nothing.
Future<void> launch988(BuildContext context, String scheme) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final noPhone = context.t(WellnessMira.crisisNoPhone);
  bool ok;
  try {
    ok = await launchUrl(Uri(scheme: scheme, path: '988'));
  } on Object {
    ok = false;
  }
  if (!ok) messenger?.showSnackBar(SnackBar(content: Text(noPhone)));
}
