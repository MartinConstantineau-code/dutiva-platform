// 9-8-8, wherever the app names it, is a way to reach the line: a tap
// offers to call or text it, as the crisis card does, or, where this
// device can't place a call (a tablet, a laptop), says how else to reach
// it. Used under Mira's conversation, on the hard-day card, under a pause
// and at the foot of the library and the knowledge centre.

import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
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
    return Text.rich(
      TextSpan(style: widget.style, children: spans),
      textAlign: widget.textAlign,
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
                  launchUrl(Uri(scheme: 'tel', path: '988'));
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
                  launchUrl(Uri(scheme: 'sms', path: '988'));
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
