// A conversation with an assistant, drawn the same way in every app (the
// Advisor audit, 2026-11-30): the box (Enter sends on a computer), the
// list that opens at the newest message and follows a new reply, an answer
// as wide as the pane allows, Copy, and the line that says an answer
// stopped before it was finished. An app keeps its own look; these are the
// behaviours.

import 'dart:math' as math;

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_design/frame.dart' show onComputer;
import 'package:dutiva_design/markdown.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// On a computer, Enter sends and Shift+Enter adds a line; a phone's
/// return key adds a line and the send button sends. Wraps the box (its
/// `textInputAction` is [TextInputAction.newline]). A word still being
/// composed (an input method's) is never sent by its Enter.
class SendOnEnter extends StatelessWidget {
  const SendOnEnter({
    super.key,
    required this.controller,
    required this.onSend,
    required this.child,
    this.enabled = true,
  });

  final TextEditingController controller;
  final VoidCallback onSend;
  final Widget child;

  /// False while a reply is on its way: Enter does nothing then.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (!onComputer) return child;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (node, event) {
        final enter =
            event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.numpadEnter;
        if (event is! KeyDownEvent || !enter || HardwareKeyboard.instance.isShiftPressed) {
          return KeyEventResult.ignored;
        }
        final composing = controller.value.composing;
        if (composing.isValid && !composing.isCollapsed) return KeyEventResult.ignored;
        if (enabled) onSend();
        return KeyEventResult.handled;
      },
      child: child,
    );
  }
}

/// The line under the box on a computer, so the keys are not a surprise.
String enterSendsHint(BuildContext context) =>
    onComputer ? context.t(ConversationText.enterSends) : '';

/// Keeps a conversation at its newest message: at the end when it opens,
/// and at the start of a new reply when one comes (a long answer is read
/// from its first line). Give [scroll] to the message list and [newest] to
/// the newest reply.
class ConversationFollow {
  final scroll = ScrollController();
  final newest = GlobalKey(debugLabel: 'newest reply');

  /// Shows the end of the conversation, once it is laid out.
  void toEnd() {
    void jump() {
      if (scroll.hasClients) scroll.jumpTo(scroll.position.maxScrollExtent);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      jump();
      // A list lays out lazily: once more, after it has.
      WidgetsBinding.instance.addPostFrameCallback((_) => jump());
    });
  }

  /// Shows the start of the newest reply.
  void toNewest({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = newest.currentContext;
      if (context == null || !context.mounted) {
        toEnd();
        return;
      }
      final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      Scrollable.ensureVisible(
        context,
        alignment: 0.02,
        duration: animate && !still ? Motion.fast : Duration.zero,
        curve: Curves.easeOut,
      );
    });
  }

  void dispose() => scroll.dispose();
}

/// Conversation measure is component-internal geometry: a comfortable text
/// line, narrower than either generated reading or working columns.
const answerLineWidth = 680.0;
const answerMinimumWidth = 280.0;

/// The widest an answer reads in a pane [paneWidth] wide: most of the pane
/// on a phone, never more than a comfortable line on a computer.
double answerMaxWidth(double paneWidth) =>
    math.min(answerLineWidth, math.max(answerMinimumWidth, paneWidth * 0.85));

/// A message, as wide as [answerMaxWidth] allows, on its side: the
/// person's at the end, the assistant's at the start.
class AnswerWidth extends StatelessWidget {
  const AnswerWidth({super.key, required this.mine, required this.child});

  final bool mine;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Align(
      alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: answerMaxWidth(box.maxWidth)),
        child: child,
      ),
    ),
  );
}

/// The colour for quiet words and icons: the shared tokens where the app's
/// theme carries them, the theme's own scheme otherwise.
Color _quiet(BuildContext context) =>
    Theme.of(context).extension<DutivaTokens>()?.text2 ??
    Theme.of(context).colorScheme.onSurfaceVariant;

/// Copies a reply as plain text (no asterisks), and says so.
class CopyReply extends StatelessWidget {
  const CopyReply(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => IconButton(
    key: const ValueKey('reply-copy'),
    tooltip: context.t(ConversationText.copy),
    iconSize: 16,
    color: _quiet(context),
    icon: const Icon(LucideIcons.copy),
    onPressed: () async {
      await Clipboard.setData(ClipboardData(text: markdownPlain(text)));
      if (!context.mounted) return;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(context.t(ConversationText.copied))));
    },
  );
}

/// The line under an answer that stopped before it was finished, with the
/// way to ask for the rest.
class CutShortNotice extends StatelessWidget {
  const CutShortNotice({super.key, required this.onContinue, this.enabled = true});

  /// Sends [ConversationText.keepGoingAsk] as the person's next words.
  final VoidCallback onContinue;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final quiet = _quiet(context);
    return Wrap(
      key: const ValueKey('reply-cut-short'),
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: Space.sm,
      children: [
        Icon(LucideIcons.textCursor, size: 16, color: quiet),
        Text(context.t(ConversationText.cutShort), style: TextStyle(color: quiet)),
        TextButton(
          key: const ValueKey('reply-continue'),
          onPressed: enabled ? onContinue : null,
          child: Text(context.t(ConversationText.keepGoing)),
        ),
      ],
    );
  }
}

/// Under an assistant's answer: Copy, anything the app adds beside it, and
/// on the newest answer that stopped too soon, the way to ask for the rest
/// ([cutShort] when the core says so, read from the words otherwise).
class ReplyTools extends StatelessWidget {
  const ReplyTools({
    super.key,
    required this.text,
    this.newest = false,
    this.cutShort,
    this.onContinue,
    this.enabled = true,
    this.beside = const [],
  });

  final String text;
  final bool newest;
  final bool? cutShort;

  /// Sends [ConversationText.keepGoingAsk]; null where an app cannot.
  final VoidCallback? onContinue;
  final bool enabled;
  final List<Widget> beside;

  @override
  Widget build(BuildContext context) {
    final go = onContinue;
    final stopped = newest && go != null && (cutShort ?? endsMidSentence(text));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: Space.sm,
          children: [CopyReply(text), ...beside],
        ),
        if (stopped) CutShortNotice(onContinue: go, enabled: enabled),
      ],
    );
  }
}

/// Words that never end a finished sentence.
const _openEndings = {
  'and', 'or', 'the', 'of', 'to', 'a', 'an', 'with', 'for', 'in', 'et', 'ou', 'le', 'la', //
  'les', 'de', 'des', 'du', 'à', 'pour', 'avec', 'un', 'une', 'dans',
};

/// A reply that stops mid-sentence: on a comma, a colon or an open
/// bracket, or on a word no sentence ends with. HR's core marks its
/// replies itself (`ends_mid_sentence` in `hr_advisor.rs`, the same rule);
/// the other assistants' replies are read here until their cores do.
bool endsMidSentence(String text) {
  var t = text.trimRight();
  while (t.isNotEmpty && '*_`'.contains(t[t.length - 1])) {
    t = t.substring(0, t.length - 1).trimRight();
  }
  if (t.isEmpty) return false;
  if (',;:([-–—/'.contains(t[t.length - 1])) return true;
  final tail = t.length > 300 ? t.substring(t.length - 300) : t;
  if ('('.allMatches(tail).length > ')'.allMatches(tail).length) return true;
  final word = t.split(RegExp(r'\s')).last.toLowerCase();
  return _openEndings.contains(word);
}
