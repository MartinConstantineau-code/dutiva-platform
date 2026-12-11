// The Knowledge Centre's review desk (the web's KnowledgeReviewPage), for
// staff: sources to approve, topics to publish, and what is live now.
// Each draft shows both languages, the passages behind it and what is worth
// a look. Going ahead asks for one confirmation; sending back (or
// withdrawing something live) needs a note. A topic waits for its sources.
// The server decides who is staff and holds every rule; the core checks the
// shape of each decision. After the desk loads and after each decision,
// the core makes what review let through findable by Mira; when the
// embedding model is down, a notice says how many wait, with "Try again".

import 'dart:async';

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'adaptive.dart';
import 'core_port.dart';
import 'failures.dart';
import 'sections.dart';
import 'strings.dart';

class ReviewDeskScreen extends StatefulWidget {
  const ReviewDeskScreen({super.key, required this.core});
  final CorePort core;

  @override
  State<ReviewDeskScreen> createState() => _ReviewDeskScreenState();
}

class _ReviewDeskScreenState extends State<ReviewDeskScreen> {
  ReviewDesk? _desk;
  bool _forbidden = false;

  /// A load that failed for another reason (offline, the server down):
  /// the desk stays as it was, with what went wrong and "Try again".
  Failure? _failure;

  /// Reviewed items Mira cannot find yet, and whether a try is running.
  int _pending = 0;
  bool _indexing = false;

  /// As the web: after the desk loads and after each decision, make what
  /// review let through findable by Mira. A failure keeps the notice; the
  /// decision itself is already saved.
  Future<void> _index() async {
    if (_indexing) return;
    setState(() => _indexing = true);
    try {
      final left = await widget.core.indexReviewedKnowledge();
      if (mounted) setState(() => _pending = left);
    } on Failure {
      // The notice stays with its retry.
    } finally {
      if (mounted) setState(() => _indexing = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await widget.core.knowledgeReview();
      if (!mounted) return;
      setState(() {
        _desk = d;
        _failure = null;
      });
      unawaited(_index());
    } on Failure catch (f) {
      if (!mounted) return;
      // Only the server's refusal (not staff) closes the desk.
      setState(() {
        if (f.kind == FailureKind.rejected) {
          _forbidden = true;
        } else {
          _failure = f;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final text = Theme.of(context).textTheme;
    final d = _desk;
    final draftsA = d?.appraisals.where((a) => !a.approved).toList() ?? const [];
    final draftsT = d?.topics.where((x) => !x.published).toList() ?? const [];
    final liveA = d?.appraisals.where((a) => a.approved).toList() ?? const [];
    final liveT = d?.topics.where((x) => x.published).toList() ?? const [];
    Widget heading(Msg title, Msg hint) => Padding(
      padding: const EdgeInsets.only(top: WellnessSpace.xl, bottom: WellnessSpace.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.t(title), style: text.titleLarge),
          Text(context.t(hint), style: TextStyle(color: t.text2, height: 1.5)),
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(title: Text(context.t(WellnessReview.title))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(WellnessSpace.lg),
          children: [
            if (_forbidden)
              Text(context.t(WellnessReview.forbidden), style: TextStyle(color: t.text2))
            else if (_failure case final f?) ...[
              Text(
                context.t(failureMessage(f)),
                key: const ValueKey('review-failure'),
                style: TextStyle(color: t.text2),
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  key: const ValueKey('review-retry'),
                  onPressed: () {
                    setState(() => _failure = null);
                    _load();
                  },
                  child: Text(context.t(WellnessCommon.tryAgain)),
                ),
              ),
            ],
            if (!_forbidden && d == null && _failure == null)
              const Center(child: CircularProgressIndicator.adaptive()),
            if (!_forbidden && d != null) ...[
              Text(context.t(WellnessReview.intro), style: TextStyle(color: t.text2, height: 1.6)),
              if (_pending > 0)
                Container(
                  key: const ValueKey('review-pending'),
                  margin: const EdgeInsets.only(top: WellnessSpace.md),
                  padding: const EdgeInsets.all(WellnessSpace.md),
                  decoration: BoxDecoration(
                    color: t.surface2,
                    borderRadius: BorderRadius.circular(WellnessRadii.control),
                  ),
                  child: Semantics(
                    liveRegion: true,
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            context.tf(WellnessReview.pending, {'n': '$_pending'}),
                            style: TextStyle(color: t.text2, height: 1.5),
                          ),
                        ),
                        TextButton(
                          key: const ValueKey('review-index'),
                          onPressed: _indexing ? null : _index,
                          child: Text(context.t(WellnessReview.indexAgain)),
                        ),
                      ],
                    ),
                  ),
                ),
              if (draftsA.isEmpty && draftsT.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: WellnessSpace.lg),
                  child: Text(context.t(WellnessReview.clear), style: TextStyle(color: t.text3)),
                ),
              if (draftsA.isNotEmpty) ...[
                heading(WellnessReview.sourcesTitle, WellnessReview.sourcesHint),
                CappedList(
                  count: draftsA.length,
                  cap: 3,
                  toggleKey: 'review-draft-sources-cap',
                  row: (i) => _AppraisalCard(core: widget.core, a: draftsA[i], onDone: _load),
                  showAllLabel: () => cappedShowAll(context, draftsA.length),
                  showFewerLabel: context.t(S.showFewer),
                ),
              ],
              if (draftsT.isNotEmpty) ...[
                heading(WellnessReview.topicsTitle, WellnessReview.topicsHint),
                CappedList(
                  count: draftsT.length,
                  cap: 3,
                  toggleKey: 'review-draft-topics-cap',
                  row: (i) => _TopicCard(core: widget.core, topic: draftsT[i], onDone: _load),
                  showAllLabel: () => cappedShowAll(context, draftsT.length),
                  showFewerLabel: context.t(S.showFewer),
                ),
              ],
              if (liveA.isNotEmpty || liveT.isNotEmpty) ...[
                heading(WellnessReview.liveTitle, WellnessReview.liveHint),
                CappedList(
                  count: liveA.length,
                  cap: 3,
                  toggleKey: 'review-live-sources-cap',
                  row: (i) => _AppraisalCard(core: widget.core, a: liveA[i], onDone: _load),
                  showAllLabel: () => cappedShowAll(context, liveA.length),
                  showFewerLabel: context.t(S.showFewer),
                ),
                CappedList(
                  count: liveT.length,
                  cap: 3,
                  toggleKey: 'review-live-topics-cap',
                  row: (i) => _TopicCard(core: widget.core, topic: liveT[i], onDone: _load),
                  showAllLabel: () => cappedShowAll(context, liveT.length),
                  showFewerLabel: context.t(S.showFewer),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// A field in both languages, English then French.
class _Both extends StatelessWidget {
  const _Both({required this.label, required this.pair});
  final Msg label;
  final BiText pair;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    if (pair.en.isEmpty && pair.fr.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: WellnessSpace.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.t(label),
            style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
          ),
          Text('EN  ${pair.en}', style: TextStyle(color: t.text, height: 1.5)),
          Text('FR  ${pair.fr}', style: TextStyle(color: t.text2, height: 1.5)),
        ],
      ),
    );
  }
}

class _Evidence extends StatelessWidget {
  const _Evidence({required this.evidence, required this.flags, required this.note});
  final List<ReviewEvidence> evidence;
  final List<String> flags;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final small = TextStyle(color: t.text2, fontSize: WellnessTypeScale.bodySmall, height: 1.5);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (note case final n?)
          Padding(
            padding: const EdgeInsets.only(top: WellnessSpace.sm),
            child: Text('${context.t(WellnessReview.sentBack)} $n', style: small),
          ),
        if (flags.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: WellnessSpace.sm),
            child: Text(
              '${context.t(WellnessReview.flags)}: ${flags.join(' · ')}',
              style: TextStyle(color: t.clay, fontSize: WellnessTypeScale.bodySmall),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: WellnessSpace.sm),
          child: Text(
            context.t(WellnessReview.evidence),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        if (evidence.isEmpty)
          Text(context.t(WellnessReview.noEvidence), style: small)
        else
          for (final e in evidence)
            Padding(
              padding: const EdgeInsets.only(top: WellnessSpace.xs),
              child: Text(
                [
                  if (e.line case final l?) context.tf(WellnessReview.line, {'n': '$l'}),
                  '“${e.quote}”',
                  e.supports,
                ].where((s) => s.isNotEmpty).join(' · '),
                style: small,
              ),
            ),
      ],
    );
  }
}

/// The decision: go ahead after one confirmation, or send back with a note
/// (withdraw, when it is live).
class _Decide extends StatefulWidget {
  const _Decide({
    required this.label,
    required this.confirm,
    required this.live,
    required this.onAct,
    this.blocked,
  });
  final Msg label;
  final Msg confirm;
  final bool live;
  final String? blocked;
  final Future<void> Function(String action, String? note) onAct;

  @override
  State<_Decide> createState() => _DecideState();
}

class _DecideState extends State<_Decide> {
  bool _checked = false;
  bool _back = false;
  bool _busy = false;
  bool _failed = false;
  final _note = TextEditingController();

  @override
  void initState() {
    super.initState();
    _note.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _run(String action, String? note) async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      await widget.onAct(action, note);
      Feel.commit();
    } on Object {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: WellnessSpace.sm),
        if (_failed) Text(context.t(WellnessReview.err), style: TextStyle(color: t.clay)),
        if (_back) ...[
          TextField(
            key: const ValueKey('review-note'),
            controller: _note,
            maxLength: 500,
            minLines: 2,
            maxLines: 5,
            decoration: InputDecoration(labelText: context.t(WellnessReview.noteLabel)),
          ),
          Wrap(
            spacing: WellnessSpace.sm,
            children: [
              FilledButton(
                key: const ValueKey('review-send'),
                onPressed: _note.text.trim().isEmpty || _busy
                    ? null
                    : () => _run('send_back', _note.text),
                child: Text(context.t(WellnessReview.send)),
              ),
              TextButton(
                onPressed: () => setState(() => _back = false),
                child: Text(context.t(WellnessCommon.cancel)),
              ),
            ],
          ),
        ] else ...[
          if (widget.blocked case final b?)
            Text(b, style: TextStyle(color: t.text2))
          else if (!widget.live) ...[
            CheckboxListTile.adaptive(
              key: const ValueKey('review-confirm'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _checked,
              onChanged: (v) => setState(() => _checked = v ?? false),
              title: Text(
                context.t(widget.confirm),
                style: const TextStyle(fontSize: WellnessTypeScale.bodySmall),
              ),
            ),
          ],
          Wrap(
            spacing: WellnessSpace.sm,
            children: [
              if (!widget.live && widget.blocked == null)
                FilledButton(
                  key: const ValueKey('review-go'),
                  onPressed: _checked && !_busy ? () => _run('go', null) : null,
                  child: Text(context.t(widget.label)),
                ),
              TextButton(
                key: const ValueKey('review-back'),
                onPressed: () => setState(() => _back = true),
                child: Text(context.t(widget.live ? WellnessReview.withdraw : WellnessReview.back)),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _AppraisalCard extends StatelessWidget {
  const _AppraisalCard({required this.core, required this.a, required this.onDone});
  final CorePort core;
  final ReviewAppraisal a;
  final Future<void> Function() onDone;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    return Card(
      key: ValueKey('appraisal-${a.sourceKey}'),
      child: Padding(
        padding: const EdgeInsets.all(WellnessSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(a.sourceTitle, style: Theme.of(context).textTheme.titleMedium),
            Text(
              [a.license ?? context.t(WellnessReview.noLicense), a.sourceType].join(' · '),
              style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
            ),
            if (a.sourceUrl case final url?)
              TextButton(
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                onPressed: () => launchUrl(Uri.parse(url)),
                child: Text(context.t(WellnessReview.openSource)),
              ),
            _Both(label: WellnessReview.published, pair: a.published),
            _Both(label: WellnessReview.place, pair: a.jurisdiction),
            _Both(label: WellnessReview.strengths, pair: a.strengths),
            _Both(label: WellnessReview.limits, pair: a.limits),
            _Both(label: WellnessReview.notFor, pair: a.notFor),
            _Evidence(evidence: a.evidence, flags: a.flags, note: a.reviewNote),
            _Decide(
              label: WellnessReview.approve,
              confirm: WellnessReview.confirmAppraisal,
              live: a.approved,
              onAct: (action, note) async {
                await core.reviewKnowledgeItem(
                  'appraisal',
                  a.sourceKey,
                  action == 'go' ? 'approve' : action,
                  note: note,
                );
                await onDone();
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _TopicCard extends StatelessWidget {
  const _TopicCard({required this.core, required this.topic, required this.onDone});
  final CorePort core;
  final ReviewTopic topic;
  final Future<void> Function() onDone;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final x = topic;
    final notReady = x.sources.where((s) => !s.approved).toList();
    return Card(
      key: ValueKey('review-topic-${x.slug}'),
      child: Padding(
        padding: const EdgeInsets.all(WellnessSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(x.title.en, style: Theme.of(context).textTheme.titleMedium),
            Text(x.title.fr, style: TextStyle(color: t.text2)),
            _Both(label: WellnessReview.summary, pair: x.summary),
            _Both(label: WellnessReview.body, pair: x.body),
            _Both(label: WellnessKnowledge.sureness, pair: x.sureness),
            if (x.differences case final d?) _Both(label: WellnessKnowledge.differences, pair: d),
            Padding(
              padding: const EdgeInsets.only(top: WellnessSpace.sm),
              child: Text(
                context.t(WellnessKnowledge.sources),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            for (final s in x.sources)
              Text(
                [
                  s.title,
                  ?s.license,
                  context.t(
                    s.approved ? WellnessReview.statusApproved : WellnessReview.statusWaiting,
                  ),
                ].join(' · '),
                style: TextStyle(color: t.text2, fontSize: WellnessTypeScale.bodySmall),
              ),
            _Evidence(evidence: x.evidence, flags: x.flags, note: x.reviewNote),
            _Decide(
              label: WellnessReview.publish,
              confirm: WellnessReview.confirmTopic,
              live: x.published,
              blocked: notReady.isNotEmpty && !x.published
                  ? context.tf(WellnessReview.blocked, {
                      'sources': notReady.map((s) => s.title).join(', '),
                    })
                  : null,
              onAct: (action, note) async {
                await core.reviewKnowledgeItem(
                  'topic',
                  x.slug,
                  action == 'go' ? 'publish' : action,
                  note: note,
                );
                await onDone();
              },
            ),
          ],
        ),
      ),
    );
  }
}
