// The guided annual review (A10.5, D35), as the web has it and in its
// order: the falsification tests first, before anything that could colour
// the answer; then where the goals stand, the drop rehearsed again, what
// changes and why, and signing again. It runs on a draft started from the
// Charter in force; the core checks every test is answered, the server
// sets the next review a year on and logs the review.

import 'dart:convert';

import 'package:dutiva_bridge/dutiva_bridge.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/invest.dart';
import 'package:material_ui/material_ui.dart';

import 'adaptive.dart';
import 'book.dart';
import 'charter_builder.dart' show ArticleBody, articleTitles;
import 'failures.dart';

typedef _B = InvestCharterBuilder;

/// Starts (or continues) the draft the review signs, then opens it.
Future<void> openCharterReview(BuildContext context, Book book) async {
  try {
    if (book.draft == null) await book.startCharterDraft();
  } on Failure catch (f) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.t(failureMessage(f)))));
    }
    return;
  }
  if (!context.mounted) return;
  await Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => CharterReviewScreen(book: book)));
}

class CharterReviewScreen extends StatefulWidget {
  const CharterReviewScreen({super.key, required this.book});
  final Book book;

  @override
  State<CharterReviewScreen> createState() => _CharterReviewScreenState();
}

class _CharterReviewScreenState extends State<CharterReviewScreen> {
  int _step = 0;
  final _answers = <String, String>{};
  final _reason = TextEditingController();
  final _name = TextEditingController();
  bool _busy = false;

  Book get book => widget.book;

  static const _steps = 5;

  @override
  void initState() {
    super.initState();
    _reason.addListener(() => setState(() {}));
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _reason.dispose();
    _name.dispose();
    book.saveDraft();
    super.dispose();
  }

  /// The tests of the version being signed: the ones the server checks.
  List<(String, String)> _tests() {
    final d = book.draft;
    if (d == null) return const [];
    final body = jsonDecode(d.body) as Map<String, dynamic>;
    final list = ((body['governance'] as Map?)?['falsification'] as List?) ?? const [];
    return [
      for (final t in list.cast<Map>())
        if ('${t['text'] ?? ''}'.trim().isNotEmpty) ('${t['id']}', '${t['text']}'),
    ];
  }

  bool _ready(int step) => switch (step) {
    0 => _tests().every((t) => _answers.containsKey(t.$1)),
    3 => book.reasonWords(_reason.text) >= 20,
    4 => _name.text.trim().isNotEmpty && !_busy,
    _ => true,
  };

  Future<void> _sign() async {
    final draft = book.draft;
    if (draft == null) return;
    setState(() => _busy = true);
    try {
      await book.signCharterReview(draft.id, _name.text, _reason.text, [
        for (final t in _tests()) ReviewAnswer(id: t.$1, result: _answers[t.$1]!),
      ]);
      Feel.commit();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tf(_B.reviewSigned, {'v': '${book.charter?.version ?? ''}'})),
        ),
      );
      Navigator.of(context).pop();
    } on Failure catch (f) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(context.t(failureMessage(f)))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: book,
      builder: (context, _) {
        final t = DutivaTokens.of(context);
        final (question, hint) = switch (_step) {
          0 => (_B.reviewFalsify, _B.reviewFalsifyHint),
          1 => (_B.reviewGoals, _B.reviewGoalsHint),
          2 => (_B.reviewRehearse, _B.reviewRehearseHint),
          3 => (_B.reviewDiff, null),
          _ => (_B.reviewSign, _B.signHint),
        };
        final last = _step == _steps - 1;
        return Scaffold(
          appBar: AppBar(title: Text(context.t(_B.reviewTitle))),
          body: book.draft == null
              ? const Center(child: CircularProgressIndicator.adaptive())
              : Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, 0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${_step + 1} / $_steps',
                                style: TextStyle(color: t.text3, fontSize: TypeScale.label),
                              ),
                              Semantics(
                                header: true,
                                child: Text(
                                  context.t(question),
                                  key: ValueKey('review-step-$_step'),
                                  style: const TextStyle(
                                    fontSize: TypeScale.title,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (hint != null)
                                Text(context.t(hint), style: TextStyle(color: t.text2)),
                            ],
                          ),
                        ),
                        Expanded(child: _content(context)),
                        SafeArea(
                          top: false,
                          child: Padding(
                            padding: const EdgeInsets.all(Space.lg),
                            child: Row(
                              children: [
                                if (_step > 0)
                                  TextButton(
                                    key: const ValueKey('review-back'),
                                    onPressed: () => setState(() => _step--),
                                    child: Text(context.t(InvestCommon.back)),
                                  ),
                                const Spacer(),
                                FilledButton(
                                  key: const ValueKey('review-next'),
                                  onPressed: !_ready(_step)
                                      ? null
                                      : last
                                      ? _sign
                                      : () {
                                          Feel.selection();
                                          setState(() => _step++);
                                        },
                                  child: Text(context.t(last ? _B.reviewSign : InvestCommon.next)),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
        );
      },
    );
  }

  Widget _content(BuildContext context) {
    final t = DutivaTokens.of(context);
    final pad = const EdgeInsets.all(Space.lg);
    switch (_step) {
      case 0:
        final tests = _tests();
        return ListView(
          padding: pad,
          children: [
            if (tests.isEmpty) Text(context.t(_B.reviewNoTests), style: TextStyle(color: t.text2)),
            for (final (id, text) in tests)
              Card(
                margin: const EdgeInsets.only(bottom: Space.md),
                child: Padding(
                  padding: const EdgeInsets.all(Space.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('“$text”'),
                      const SizedBox(height: Space.sm),
                      Wrap(
                        spacing: Space.sm,
                        children: [
                          for (final (r, label) in [
                            ('held', _B.resultHeld),
                            ('failed', _B.resultFailed),
                            ('unclear', _B.resultUnclear),
                          ])
                            ChoiceChip(
                              key: ValueKey('test-$id-$r'),
                              label: Text(context.t(label)),
                              selected: _answers[id] == r,
                              onSelected: (_) {
                                Feel.selection();
                                setState(() => _answers[id] = r);
                              },
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      case 1:
        final goals = book.charter?.goals ?? const [];
        return ListView(
          padding: pad,
          children: [
            for (final g in goals)
              Card(
                key: ValueKey('review-goal-${g.id}'),
                child: ListTile(
                  title: Text(g.name),
                  subtitle: Text(
                    [
                      if (g.requiredPct == null && (double.tryParse(g.fundedPct ?? '') ?? 0) >= 100)
                        context.t(InvestCharterArticles.funded)
                      else if (g.requiredPct != null)
                        context.tf(InvestCharterArticles.needsRate, {
                          'pct': formatPct(g.requiredPct!, french: context.isFrench),
                        }),
                      if (g.fundedPct != null && g.basePct != null)
                        context.tf(InvestCharterArticles.fundedRatio, {
                          'pct': formatPct(g.fundedPct!, french: context.isFrench),
                          'rate': formatPct(g.basePct!, french: context.isFrench),
                        }),
                    ].join(' '),
                  ),
                  trailing: Text(
                    context.t(InvestCharter.ruleStatus[g.status] ?? Msg(g.status, g.status)),
                    style: TextStyle(color: t.status(g.status)),
                  ),
                ),
              ),
          ],
        );
      case 2:
        return ArticleBody(book: book, article: 'a3');
      case 3:
        final changed = book.draft?.changed ?? const [];
        final words = book.reasonWords(_reason.text);
        return ListView(
          padding: pad,
          children: [
            Text(
              changed.isEmpty
                  ? context.t(_B.reviewDiffNone)
                  : context.tf(_B.reviewDiffParts, {
                      'parts': [
                        for (final id in changed) context.t(articleTitles[id]?.$1 ?? Msg(id, id)),
                      ].join(', '),
                    }),
              key: const ValueKey('review-changed'),
            ),
            const SizedBox(height: Space.md),
            TextField(
              key: const ValueKey('review-reason'),
              controller: _reason,
              minLines: 2,
              maxLines: 6,
              decoration: InputDecoration(
                labelText: context.t(_B.signReason),
                helperText:
                    '${context.t(_B.signReasonHint)} '
                    '${context.tf(InvestTrades.oopCount, {'n': '$words', 'min': '20'})}',
                helperMaxLines: 4,
              ),
            ),
          ],
        );
      default:
        return ListView(
          padding: pad,
          children: [
            TextField(
              key: const ValueKey('review-name'),
              controller: _name,
              autofillHints: const [AutofillHints.name],
              decoration: InputDecoration(labelText: context.t(_B.signName)),
            ),
          ],
        );
    }
  }
}
