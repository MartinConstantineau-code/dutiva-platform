// Mira's figure where she appears (docs/plans/mira-avatar.md, release C1):
// her face in a call, beside the strip and in the video call, and the small
// figure on her tab. Until the server sends her expression, it follows
// what is happening: listening while the member talks or writes, thinking
// while her reply is written, at ease while she speaks (a smile for her
// greeting and her first line). Never calm while she speaks: calm closes
// her eyes.
//
// The figure itself is `package:dutiva_mira`; her lips come from the
// call's MiraSpeaker. The disclosure is drawn by each screen she is on.

import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:dutiva_mira/dutiva_mira.dart';
import 'package:flutter/widgets.dart';

import 'mira.dart';
import 'mira_speaker.dart';
import 'voice.dart';

/// Her expression in a call, from its phase.
MiraExpression callExpression(CallController call) {
  if (call.greeting) return MiraExpression.smile;
  final v = call.view;
  return switch (v.state) {
    'listening' when !v.muted => MiraExpression.listening,
    'thinking' => MiraExpression.thinking,
    'speaking' => call.speaker.started <= 1 ? MiraExpression.smile : MiraExpression.neutral,
    _ => MiraExpression.neutral,
  };
}

/// Her expression on her tab, outside a call.
MiraExpression tabExpression(MiraConversation mira) {
  if (mira.pendingText != null) return MiraExpression.thinking;
  if (mira.draft.text.trim().isNotEmpty) return MiraExpression.listening;
  return MiraExpression.neutral;
}

/// Mira in a call: her face follows the call, her lips its voice. She
/// waves as she greets.
class CallFigure extends StatefulWidget {
  const CallFigure({
    super.key,
    required this.call,
    this.view = MiraView.close,
    this.room = true,
    this.insets = EdgeInsets.zero,
  });
  final CallController call;
  final MiraView view;

  /// Her office behind her.
  final bool room;

  /// The parts of her box the screen's panels cover.
  final EdgeInsets insets;

  @override
  State<CallFigure> createState() => _CallFigureState();
}

class _CallFigureState extends State<CallFigure> {
  late final MiraController _mira = MiraController(
    expression: callExpression(widget.call),
    view: widget.view,
  );
  late SpeakerTap _tap;
  bool _waved = false;

  @override
  void initState() {
    super.initState();
    _listen(widget.call);
    _sync();
  }

  @override
  void didUpdateWidget(CallFigure old) {
    super.didUpdateWidget(old);
    if (!identical(old.call, widget.call)) {
      _unlisten(old.call);
      _listen(widget.call);
      _sync();
    }
    if (old.view != widget.view) _mira.setView(widget.view);
  }

  @override
  void dispose() {
    _unlisten(widget.call);
    _mira.dispose();
    super.dispose();
  }

  void _listen(CallController call) {
    _tap = call.speaker.tap();
    call.addListener(_sync);
    call.speaker.addListener(_sync);
  }

  void _unlisten(CallController call) {
    call.removeListener(_sync);
    call.speaker.removeListener(_sync);
    call.speaker.untap(_tap);
  }

  void _sync() {
    final call = widget.call;
    final e = callExpression(call);
    if (e != _mira.expression) _mira.setExpr(e);
    if (call.greeting && !_waved) {
      _waved = true;
      _mira.setGesture(MiraGesture.wave);
    }
    // Her voice is hers while she speaks; her turn over, her hands rest.
    final voice = call.speaking ? _tap : null;
    if (!identical(_mira.voice, voice)) {
      if (voice == null) _tap.clear();
      _mira.voice = voice;
    }
  }

  @override
  Widget build(BuildContext context) => MiraFigure(
    controller: _mira,
    insets: widget.insets,
    room: widget.room,
    semanticLabel: context.t(WellnessVoice.figure),
  );
}

/// The small figure on her tab: listening while the member writes,
/// thinking while her reply is written.
class TabFigure extends StatefulWidget {
  const TabFigure({
    super.key,
    required this.mira,
    this.view = MiraView.half,
    this.room = false,
    this.animate = true,
  });
  final MiraConversation mira;
  final MiraView view;
  final bool room;

  /// False for an avatar: a still pose that follows her expression
  /// ([MiraFigure.animate]).
  final bool animate;

  @override
  State<TabFigure> createState() => _TabFigureState();
}

class _TabFigureState extends State<TabFigure> {
  late final MiraController _mira = MiraController(
    expression: tabExpression(widget.mira),
    view: widget.view,
  );

  @override
  void initState() {
    super.initState();
    widget.mira.addListener(_sync);
    widget.mira.draft.addListener(_sync);
  }

  @override
  void didUpdateWidget(TabFigure old) {
    super.didUpdateWidget(old);
    if (!identical(old.mira, widget.mira)) {
      old.mira.removeListener(_sync);
      old.mira.draft.removeListener(_sync);
      widget.mira.addListener(_sync);
      widget.mira.draft.addListener(_sync);
      _sync();
    }
    if (old.view != widget.view) _mira.setView(widget.view);
  }

  @override
  void dispose() {
    widget.mira.removeListener(_sync);
    widget.mira.draft.removeListener(_sync);
    _mira.dispose();
    super.dispose();
  }

  void _sync() {
    final e = tabExpression(widget.mira);
    if (e != _mira.expression) _mira.setExpr(e);
  }

  @override
  Widget build(BuildContext context) => MiraFigure(
    controller: _mira,
    room: widget.room,
    animate: widget.animate,
    semanticLabel: context.t(WellnessVoice.figure),
  );
}
