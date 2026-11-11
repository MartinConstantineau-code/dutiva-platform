// Mira's conversation as a screen: what was said, oldest at the top, the
// reply streaming in, and the composer with the 9-8-8 notice under it,
// always visible (the web's MiraChat). An empty conversation offers three
// starters that fill the composer. Her proposals to remember something
// wait for the member's answer.
//
// Not native yet: other conversations, photos, voice, feedback, editing a
// turn, and the proposals whose screens are not built (exercises,
// screeners, paths).

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'mira.dart';

class MiraScreen extends StatefulWidget {
  const MiraScreen({super.key, required this.mira, this.openPractices, this.onExercise});
  final MiraConversation mira;

  /// Opens the guided practices (the web's "Practices" in her drawer).
  final VoidCallback? openPractices;

  /// Runs an exercise the member started from Mira's suggestion.
  final void Function(ExerciseRun run)? onExercise;

  @override
  State<MiraScreen> createState() => _MiraScreenState();
}

class _MiraScreenState extends State<MiraScreen> {
  final _scroll = ScrollController();

  MiraConversation get mira => widget.mira;

  @override
  void initState() {
    super.initState();
    mira.draft.addListener(_rebuild);
  }

  @override
  void dispose() {
    mira.draft.removeListener(_rebuild);
    _scroll.dispose();
    super.dispose();
  }

  void _rebuild() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final text = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: mira,
      builder: (context, _) => Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          actions: [
            if (widget.openPractices != null && !mira.preview)
              TextButton(
                onPressed: widget.openPractices,
                child: Text(context.t(WellnessExercise.practices)),
              ),
          ],
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.t(WellnessCommon.mira), style: text.titleLarge),
              Text(
                context.t(WellnessMira.presence),
                style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
              ),
            ],
          ),
        ),
        body: SafeArea(
          top: false,
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: wellnessReadingColumn),
              child: Column(
                children: [
                  Expanded(
                    child: Semantics(label: context.t(WellnessMira.logLabel), child: _log(context)),
                  ),
                  _Composer(mira: mira),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _log(BuildContext context) {
    final t = WellnessTokens.of(context);
    if (mira.preview) {
      return _Centered(child: Text(context.t(WellnessMira.error), textAlign: TextAlign.center));
    }
    if (mira.status == MiraStatus.loading && mira.messages.isEmpty) {
      return _Centered(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator.adaptive(),
            const SizedBox(height: WellnessSpace.md),
            Text(context.t(WellnessMira.loading), style: TextStyle(color: t.text2)),
          ],
        ),
      );
    }
    final children = <Widget>[
      if (mira.hasMore)
        Center(
          child: TextButton(
            onPressed: mira.loadingEarlier ? null : mira.loadEarlier,
            child: Text(
              context.t(mira.loadingEarlier ? WellnessMira.earlierLoading : WellnessMira.earlier),
            ),
          ),
        ),
      if (mira.messages.isEmpty && mira.pendingText == null && mira.threadId != null) ...[
        _Bubble(mine: false, text: context.t(WellnessMira.empty)),
        const SizedBox(height: WellnessSpace.md),
        Wrap(
          spacing: WellnessSpace.sm,
          runSpacing: WellnessSpace.sm,
          children: [
            for (final seed in [
              WellnessMira.seedDay,
              WellnessMira.seedLog,
              WellnessMira.seedExplain,
            ])
              ActionChip(
                label: Text(context.t(seed)),
                onPressed: () {
                  Feel.selection();
                  mira.open(context.t(seed));
                },
              ),
          ],
        ),
      ],
      for (final m in mira.messages) ...[
        _Bubble(mine: m.role == 'member', text: m.content),
        for (final p in m.proposals.where((p) => p.kind == 'memory'))
          _MemoryProposal(mira: mira, message: m, proposal: p),
        for (final p in m.proposals.where((p) => p.kind == 'guide_line' && p.guideSection != 's6'))
          _GuideProposal(mira: mira, message: m, proposal: p),
        for (final p in m.proposals.where((p) => p.kind == 'exercise' || p.kind == 'path'))
          _StartProposal(mira: mira, message: m, proposal: p, onExercise: widget.onExercise),
      ],
      if (mira.pendingText case final pending?) ...[
        _Bubble(mine: true, text: pending),
        if (mira.streamed.isNotEmpty) _Bubble(mine: false, text: mira.streamed),
        _Waiting(mira: mira),
      ],
      if (mira.error case final e?)
        Padding(
          padding: const EdgeInsets.only(top: WellnessSpace.md),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    context.t(e),
                    key: const ValueKey('mira-error'),
                    style: TextStyle(color: t.clay, height: 1.5),
                  ),
                ),
              ),
              // A failed send put the words back in the composer: sending
              // again is the retry. A conversation that did not load needs one.
              if (mira.threadId == null)
                TextButton(onPressed: mira.load, child: Text(context.t(WellnessCommon.tryAgain))),
            ],
          ),
        ),
    ];
    // Newest at the bottom, where the eye and the composer are.
    return ListView(
      controller: _scroll,
      reverse: true,
      padding: const EdgeInsets.fromLTRB(
        WellnessSpace.lg,
        WellnessSpace.lg,
        WellnessSpace.lg,
        WellnessSpace.md,
      ),
      children: children.reversed
          .map(
            (w) => Padding(
              padding: const EdgeInsets.only(bottom: WellnessSpace.sm),
              child: w,
            ),
          )
          .toList(),
    );
  }
}

class _Centered extends StatelessWidget {
  const _Centered({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(padding: const EdgeInsets.all(WellnessSpace.xl), child: child),
  );
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.mine, required this.text});
  final bool mine;
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return Align(
      alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.82),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: WellnessSpace.lg,
            vertical: WellnessSpace.md,
          ),
          decoration: BoxDecoration(
            color: mine ? t.accentSoft : t.surface,
            borderRadius: BorderRadius.circular(WellnessRadii.panel),
            border: mine ? null : Border.all(color: t.border),
          ),
          child: SelectableText(text, style: TextStyle(color: t.text, height: 1.55)),
        ),
      ),
    );
  }
}

/// While Mira answers: thinking, then still working after 45 s, or what
/// she is looking up.
class _Waiting extends StatelessWidget {
  const _Waiting({required this.mira});
  final MiraConversation mira;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final label = mira.busyTools.isNotEmpty
        ? miraBusyLabel(mira.busyTools)
        : mira.slow
        ? WellnessMira.slow
        : mira.streamed.isEmpty
        ? WellnessMira.typing
        : null;
    if (label == null) return const SizedBox.shrink();
    return Row(
      key: const ValueKey('mira-waiting'),
      children: [
        const SizedBox(width: 14, height: 14, child: CircularProgressIndicator.adaptive()),
        const SizedBox(width: WellnessSpace.sm),
        Flexible(
          child: Text(
            context.t(label),
            style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.bodySmall),
          ),
        ),
      ],
    );
  }
}

/// "Remember this": the member keeps it with Mira, on this device only, or
/// passes. Once answered it says what happened.
class _MemoryProposal extends StatelessWidget {
  const _MemoryProposal({required this.mira, required this.message, required this.proposal});
  final MiraConversation mira;
  final MiraMessage message;
  final MiraProposal proposal;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final p = proposal;
    final answered = switch ((p.status, p.scope)) {
      ('accepted', 'device') => WellnessMemoryText.keptOnDevice,
      ('accepted', _) => WellnessMemoryText.kept,
      ('declined', _) => WellnessMemoryText.passed,
      _ => null,
    };
    return Card(
      color: t.accentSoft.withValues(alpha: 0.5),
      child: Padding(
        padding: const EdgeInsets.all(WellnessSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t(WellnessMemoryText.proposeRemember),
              style: TextStyle(
                color: t.text3,
                fontSize: WellnessTypeScale.label,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: WellnessSpace.xs),
            Text(p.content ?? '', style: TextStyle(color: t.text, height: 1.5)),
            const SizedBox(height: WellnessSpace.md),
            if (answered != null)
              Text(context.t(answered), style: TextStyle(color: t.accentStrong))
            else
              Wrap(
                spacing: WellnessSpace.sm,
                runSpacing: WellnessSpace.sm,
                children: [
                  FilledButton(
                    onPressed: () {
                      Feel.commit();
                      mira.keep(message, p, deviceOnly: false);
                    },
                    child: Text(context.t(WellnessMemoryText.yes)),
                  ),
                  OutlinedButton(
                    onPressed: () {
                      Feel.commit();
                      mira.keep(message, p, deviceOnly: true);
                    },
                    child: Text(context.t(WellnessMemoryText.yesThisDevice)),
                  ),
                  TextButton(
                    onPressed: () => mira.decline(message, p),
                    child: Text(context.t(WellnessMemoryText.noThanks)),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// "Try this exercise" or "A path": started only on the member's yes.
class _StartProposal extends StatelessWidget {
  const _StartProposal({
    required this.mira,
    required this.message,
    required this.proposal,
    required this.onExercise,
  });
  final MiraConversation mira;
  final MiraMessage message;
  final MiraProposal proposal;
  final void Function(ExerciseRun run)? onExercise;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final p = proposal;
    final exercise = p.kind == 'exercise';
    final name = (exercise ? p.exerciseSlug : p.pathSlug) ?? '';
    final label = context.t(exercise ? WellnessExercise.proposal : WellnessPaths.proposal);
    final answered = switch (p.status) {
      'accepted' => WellnessMemoryText.kept,
      'declined' => WellnessMemoryText.passed,
      _ => null,
    };
    return Card(
      color: t.accentSoft.withValues(alpha: 0.5),
      child: Padding(
        padding: const EdgeInsets.all(WellnessSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$label: ${name.replaceAll('-', ' ')}', style: TextStyle(color: t.text)),
            const SizedBox(height: WellnessSpace.sm),
            if (answered != null)
              Text(context.t(answered), style: TextStyle(color: t.accentStrong))
            else
              Wrap(
                spacing: WellnessSpace.sm,
                children: [
                  FilledButton(
                    onPressed: () async {
                      Feel.commit();
                      if (exercise) {
                        final run = await mira.keepExercise(message, p);
                        if (run != null) onExercise?.call(run);
                      } else {
                        await mira.keepPath(message, p);
                      }
                    },
                    child: Text(context.t(WellnessMemoryText.yes)),
                  ),
                  TextButton(
                    onPressed: () => mira.decline(message, p),
                    child: Text(context.t(WellnessMemoryText.noThanks)),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// "A line for your guide": Mira's words, editable, added to the named
/// section only when the member says so.
class _GuideProposal extends StatefulWidget {
  const _GuideProposal({required this.mira, required this.message, required this.proposal});
  final MiraConversation mira;
  final MiraMessage message;
  final MiraProposal proposal;

  @override
  State<_GuideProposal> createState() => _GuideProposalState();
}

class _GuideProposalState extends State<_GuideProposal> {
  late final _body = TextEditingController(text: widget.proposal.content ?? '');

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final p = widget.proposal;
    final section = WellnessGuide.sectionTitles[p.guideSection];
    final answered = switch (p.status) {
      'accepted' => WellnessGuide.proposalAdded,
      'declined' => WellnessMemoryText.passed,
      _ => null,
    };
    return Card(
      color: t.accentSoft.withValues(alpha: 0.5),
      child: Padding(
        padding: const EdgeInsets.all(WellnessSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t(WellnessGuide.proposalTitle),
              style: TextStyle(
                color: t.text3,
                fontSize: WellnessTypeScale.label,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (section != null)
              Text(
                context.tf(WellnessGuide.proposalIn, {'section': context.t(section)}),
                style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
              ),
            const SizedBox(height: WellnessSpace.sm),
            if (answered != null) ...[
              Text(p.content ?? '', style: TextStyle(color: t.text, height: 1.5)),
              const SizedBox(height: WellnessSpace.sm),
              Text(context.t(answered), style: TextStyle(color: t.accentStrong)),
            ] else ...[
              TextField(
                key: ValueKey('guide-proposal-${widget.message.id}-${p.index}'),
                controller: _body,
                minLines: 1,
                maxLines: 4,
              ),
              const SizedBox(height: WellnessSpace.md),
              Wrap(
                spacing: WellnessSpace.sm,
                children: [
                  FilledButton(
                    onPressed: () {
                      if (_body.text.trim().isEmpty) return;
                      Feel.commit();
                      widget.mira.keepGuideLine(widget.message, p, _body.text);
                    },
                    child: Text(context.t(WellnessGuide.proposalAdd)),
                  ),
                  TextButton(
                    onPressed: () => widget.mira.decline(widget.message, p),
                    child: Text(context.t(WellnessMemoryText.noThanks)),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The composer: up to 4,000 characters (the count shows in the last 600),
/// Send or Stop, and the standing 9-8-8 notice under it, always.
class _Composer extends StatelessWidget {
  const _Composer({required this.mira});
  final MiraConversation mira;

  static const _max = 4000;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final left = _max - mira.draft.text.characters.length;
    final sending = mira.status == MiraStatus.sending;
    final lang = context.isFrench ? 'fr' : 'en';
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        WellnessSpace.lg,
        WellnessSpace.sm,
        WellnessSpace.lg,
        WellnessSpace.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('mira-composer'),
                  controller: mira.draft,
                  enabled: !mira.preview,
                  minLines: 1,
                  maxLines: 6,
                  maxLength: _max,
                  buildCounter: (
                    _, {
                    required currentLength,
                    required isFocused,
                    required maxLength,
                  }) => null,
                  keyboardType: TextInputType.multiline,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(hintText: context.t(WellnessMira.composer)),
                ),
              ),
              const SizedBox(width: WellnessSpace.sm),
              if (sending)
                IconButton.filledTonal(
                  tooltip: context.t(WellnessMira.stop),
                  onPressed: mira.stop,
                  icon: const Icon(LucideIcons.square, size: 18),
                )
              else
                IconButton.filled(
                  tooltip: context.t(WellnessMira.send),
                  onPressed: mira.canSend
                      ? () {
                          Feel.commit();
                          mira.send(lang);
                        }
                      : null,
                  icon: const Icon(LucideIcons.arrowUp, size: 18),
                ),
            ],
          ),
          if (left <= 600)
            Padding(
              padding: const EdgeInsets.only(top: WellnessSpace.xs),
              child: Text(
                context.tf(WellnessMira.charsLeft, {'n': '$left'}),
                style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
              ),
            ),
          const SizedBox(height: WellnessSpace.sm),
          Text(
            context.t(WellnessCommon.miraDisclaimer),
            textAlign: TextAlign.center,
            style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
          ),
        ],
      ),
    );
  }
}
