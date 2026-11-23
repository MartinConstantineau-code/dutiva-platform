// Analytics (ADR-0020): the web's HR cards, every figure the core's
// (`hr_analytics`, offline, from the device's copy). The app draws them:
// one column on a phone, two on a wide window; a bar's length is its
// figure, and every figure is also written out, for a screen reader too.

import 'package:dutiva_design/hr.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:material_ui/material_ui.dart';

import 'compliance.dart' show ComplianceScreen, TasksScreen, today;
import 'core_port.dart';
import 'records.dart' show CaseScreen, PersonForm;
import 'screens.dart';
import 'workspace.dart';

class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen({super.key, required this.workspace, this.day});
  final Workspace workspace;

  /// The day the figures are for; today on the device when not given.
  final String? day;

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  HrAnalytics? _a;
  bool _refused = false;

  @override
  void initState() {
    super.initState();
    widget.workspace.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    widget.workspace.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final a = await widget.workspace.core.analytics(widget.day ?? today());
      if (mounted) setState(() => _a = a);
    } on Failure {
      if (mounted) setState(() => _refused = true);
    }
  }

  void _open(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  void _person(String? id) {
    final p = widget.workspace.people.where((p) => p.id == id).firstOrNull;
    if (p != null) _open(PersonForm(workspace: widget.workspace, person: p));
  }

  bool get _fr => context.isFrench;
  String _month(String m) => formatMonth(m, french: _fr);
  String _day(String d) => formatDay(d, french: _fr);
  String _signed(int n) => n > 0 ? '+$n' : (n < 0 ? '−${-n}' : '0');
  String _bare(int t) => '${t ~/ 10}${_fr ? ',' : '.'}${t % 10}';
  String _tenths(int t) => formatPct('${t ~/ 10}.${t % 10}', french: _fr);

  @override
  Widget build(BuildContext context) {
    final a = _a;
    return Scaffold(
      appBar: AppBar(title: Text(context.t(HrCommon.analytics))),
      body: SafeArea(
        child: _refused
            ? Center(child: Quiet(context.t(HrStats.notAllowed)))
            : a == null
            ? const Center(child: CircularProgressIndicator.adaptive())
            : _empty(a)
            ? ListView(
                padding: const EdgeInsets.all(Space.lg),
                children: [
                  HrCard(
                    title: context.t(HrStats.emptyTitle),
                    children: [Quiet(context.t(HrStats.emptyBody))],
                  ),
                ],
              )
            : LayoutBuilder(
                builder: (context, box) {
                  final cards = _cards(a);
                  final wide = box.maxWidth >= 900;
                  return ListView(
                    key: const ValueKey('analytics'),
                    padding: const EdgeInsets.all(Space.lg),
                    children: [
                      Quiet(context.t(HrStats.liveNote)),
                      const SizedBox(height: Space.md),
                      if (!wide)
                        ...cards
                      else
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                children: [for (var i = 0; i < cards.length; i += 2) cards[i]],
                              ),
                            ),
                            const SizedBox(width: Space.md),
                            Expanded(
                              child: Column(
                                children: [for (var i = 1; i < cards.length; i += 2) cards[i]],
                              ),
                            ),
                          ],
                        ),
                    ],
                  );
                },
              ),
      ),
    );
  }

  bool _empty(HrAnalytics a) =>
      a.score == null &&
      a.active == 0 &&
      a.openCases.isEmpty &&
      a.attentionTotal == 0 &&
      !a.certifications.hasRecords &&
      !a.documents.hasRecords;

  List<Widget> _cards(HrAnalytics a) => [
    _score(a),
    _attention(a),
    _headcount(a),
    _cases(a),
    _expiries(HrStats.certsTitle, HrStats.certsSub, HrStats.certsEmpty, a.certifications, 'certs'),
    _milestones(a),
    _expiries(HrStats.docsTitle, HrStats.docsSub, HrStats.docsEmpty, a.documents, 'docs'),
    _leave(a),
    _trend(a),
  ];

  Widget _figure(String text, {Key? key}) {
    final t = DutivaTokens.of(context);
    return Text(
      text,
      key: key,
      style: dataStyle(size: 32, color: t.text1),
    );
  }

  Widget _bars(List<(String, int)> rows, {int? max}) {
    final t = DutivaTokens.of(context);
    final top = max ?? rows.fold<int>(1, (m, r) => r.$2 > m ? r.$2 : m);
    return Column(
      children: [
        for (final (label, value) in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.xs),
            child: Row(
              children: [
                SizedBox(width: 96, child: Text(label, overflow: TextOverflow.ellipsis)),
                Expanded(
                  child: ExcludeSemantics(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(Radii.pill),
                      child: LinearProgressIndicator(
                        value: top == 0 ? 0 : value / top,
                        minHeight: 8,
                        color: t.signal,
                        backgroundColor: t.signalSoft,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: Space.sm),
                SizedBox(
                  width: 40,
                  child: Text(
                    '$value',
                    textAlign: TextAlign.end,
                    style: dataStyle(color: t.text2),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _score(HrAnalytics a) {
    final t = DutivaTokens.of(context);
    final h = a.scoreHistory;
    return HrCard(
      title: context.t(HrStats.scoreTitle),
      children: [
        if (a.score case final n?) ...[
          Semantics(
            label: '${context.t(HrStats.scoreTitle)}: $n / 100',
            child: ExcludeSemantics(child: _figure('$n', key: const ValueKey('stat-score'))),
          ),
          if (a.scoreDelta case final d?)
            Text(
              context.tf(d == 0 ? HrStats.scoreDeltaFlat : HrStats.scoreDelta, {
                'delta': _signed(d),
                'month': _month(h.first.month),
              }),
              style: TextStyle(color: d < 0 ? t.neg : t.text2),
            )
          else
            Quiet(context.t(HrStats.scoreFirstPoint)),
          if (a.capped)
            Text(
              context.tf(HrStats.scoreCapped, {'ceiling': '69'}),
              style: TextStyle(color: t.neg),
            ),
          const SizedBox(height: Space.sm),
          if (h.length > 1) _bars([for (final p in h) (_month(p.month), p.value)], max: 100),
        ] else
          Quiet(context.t(HrStats.scoreEmpty)),
        TextButton(
          onPressed: () => _open(ComplianceScreen(workspace: widget.workspace)),
          child: Text(context.t(HrCommon.compliance)),
        ),
      ],
    );
  }

  String _due(HrAttention x) => switch (x.days) {
    < 0 => context.t(HrStats.overdue),
    0 => context.t(HrStats.dueToday),
    1 => context.t(HrStats.dueTomorrow),
    <= 14 => context.tf(HrStats.dueDays, {'n': '${x.days}'}),
    _ => context.tf(HrStats.dueDate, {'date': _day(x.due)}),
  };

  Widget _attention(HrAnalytics a) {
    final t = DutivaTokens.of(context);
    final more = a.attentionTotal - a.attention.length;
    return HrCard(
      title: context.t(HrStats.attentionTitle),
      children: [
        Quiet(context.t(HrStats.attentionSub)),
        if (a.attention.isEmpty) Quiet(context.t(HrStats.attentionEmpty)),
        for (final x in a.attention)
          ListTile(
            key: ValueKey('attention-${x.id}'),
            contentPadding: EdgeInsets.zero,
            title: Text(x.personName == null ? x.title : '${x.title} — ${x.personName}'),
            subtitle: Text(
              [if (x.kind == 'task') context.t(HrStats.taskKind), ?x.jurisdiction].join(' · '),
            ),
            trailing: Text(
              _due(x),
              style: TextStyle(
                color: switch (x.status) {
                  'overdue' => t.neg,
                  'due_soon' => t.warn,
                  _ => t.text2,
                },
              ),
            ),
            onTap: () => switch (x.kind) {
              'case' => _open(CaseScreen(workspace: widget.workspace, caseId: x.id)),
              'task' => _open(TasksScreen(workspace: widget.workspace)),
              'obligation' => _open(ComplianceScreen(workspace: widget.workspace)),
              _ => _person(x.personId),
            },
          ),
        if (more > 0) Quiet(context.tf(HrStats.moreAttention, {'n': '$more'})),
      ],
    );
  }

  Widget _headcount(HrAnalytics a) => HrCard(
    title: context.t(HrStats.headcountTitle),
    children: [
      if (a.active == 0)
        Quiet(context.t(HrStats.headcountEmpty))
      else ...[
        Text(
          context.tf(plural(a.active, HrStats.headcountOne, HrStats.headcountMany), {
            'n': '${a.active}',
          }),
          key: const ValueKey('stat-active'),
        ),
        const SizedBox(height: Space.sm),
        _bars([for (final c in a.headcount) (c.key, c.value)]),
        if (a.headcount.any((c) => c.key == 'FED')) Quiet(context.t(HrStats.headcountFootnote)),
      ],
    ],
  );

  Widget _cases(HrAnalytics a) {
    final c = a.openCases;
    Widget stat(Msg label, String v, String key) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _figure(v, key: ValueKey(key)),
          Quiet(context.t(label)),
        ],
      ),
    );
    return HrCard(
      title: context.t(HrStats.casesTitle),
      children: [
        if (c.isEmpty)
          Quiet(context.t(HrStats.casesEmpty))
        else ...[
          Row(
            children: [
              stat(HrStats.casesOpen, '${c.length}', 'stat-cases'),
              stat(HrStats.casesAverage, '${a.caseAverageDays}', 'stat-case-average'),
              stat(HrStats.casesOldest, '${c.first.days}', 'stat-case-oldest'),
            ],
          ),
          const SizedBox(height: Space.sm),
          for (final x in c.take(5))
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(x.title),
              trailing: Text(
                x.days == 1
                    ? context.t(HrStats.dayOne)
                    : context.tf(HrStats.days, {'n': '${x.days}'}),
              ),
              onTap: () => _open(CaseScreen(workspace: widget.workspace, caseId: x.id)),
            ),
        ],
      ],
    );
  }

  Widget _expiries(Msg title, Msg sub, Msg none, HrExpiries e, String key) {
    final t = DutivaTokens.of(context);
    return HrCard(
      title: context.t(title),
      children: [
        Quiet(context.t(sub)),
        if (!e.hasRecords)
          Quiet(context.t(HrStats.noExpiries))
        else ...[
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.xs,
            children: [
              for (final (label, n, color) in [
                (HrStats.bucketExpired, e.expired, t.neg),
                (HrStats.bucket30, e.within30, t.warn),
                (HrStats.bucket60, e.within60, t.text2),
                (HrStats.bucket90, e.within90, t.text2),
              ])
                Chip(
                  key: ValueKey('$key-${label.en}'),
                  label: Text('${context.t(label)}: $n', style: TextStyle(color: color)),
                ),
            ],
          ),
          if (e.rows.isEmpty) Quiet(context.t(none)),
          for (final x in e.rows)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(x.name),
              subtitle: Text([?x.personName, ?x.jurisdiction].join(' · ')),
              trailing: Text(_day(x.expiry), style: TextStyle(color: x.expired ? t.neg : t.text2)),
              onTap: () => _person(x.personId),
            ),
        ],
      ],
    );
  }

  Widget _milestones(HrAnalytics a) {
    final t = DutivaTokens.of(context);
    return HrCard(
      title: context.t(HrStats.milestonesTitle),
      children: [
        Quiet(context.t(HrStats.milestonesSub)),
        if (!a.hasProbationDates)
          Quiet(context.t(HrStats.noProbationDates))
        else if (a.milestones.isEmpty)
          Quiet(context.t(HrStats.milestonesEmpty)),
        for (final m in a.milestones)
          ListTile(
            key: ValueKey('milestone-${m.personId}'),
            contentPadding: EdgeInsets.zero,
            title: Text(m.name),
            subtitle: Text(
              [
                [?m.title, m.jurisdiction].join(' · '),
                if (!m.reviewTask) context.t(HrStats.noReviewTask),
              ].join('\n'),
            ),
            trailing: Text(switch (m.daysLeft) {
              0 => context.t(HrStats.endsToday),
              1 => context.t(HrStats.dayLeft),
              final n => context.tf(HrStats.daysLeft, {'n': '$n'}),
            }, style: TextStyle(color: m.reviewTask ? t.text2 : t.warn)),
            onTap: () => _person(m.personId),
          ),
      ],
    );
  }

  Widget _leave(HrAnalytics a) {
    final t = DutivaTokens.of(context);
    final back = a.onLeave.where((l) => l.imminent).length;
    return HrCard(
      title: context.t(HrStats.leaveTitle),
      children: [
        Quiet(context.t(HrStats.leaveSub)),
        if (a.onLeave.isEmpty)
          Quiet(context.t(HrStats.leaveEmpty))
        else
          Text(
            '${context.t(HrStats.onLeaveNow)}: ${a.onLeave.length} · '
            '${context.t(HrStats.returning)}: $back',
            key: const ValueKey('stat-leave'),
          ),
        for (final l in a.onLeave)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l.name),
            subtitle: Text(
              [?l.leaveType, if (l.protected) context.t(HrStats.protectedLeave)].join(' · '),
            ),
            trailing: Text(
              l.returns == null
                  ? context.t(HrStats.onLeaveNow)
                  : context.tf(HrStats.returns, {'date': _day(l.returns!)}),
              style: TextStyle(color: l.imminent ? t.signal : t.text2),
            ),
            onTap: () => _person(l.personId),
          ),
      ],
    );
  }

  Widget _trend(HrAnalytics a) {
    final t = DutivaTokens.of(context);
    final h = a.headcountHistory;
    return HrCard(
      title: context.t(HrStats.trendTitle),
      children: [
        Quiet(context.t(HrStats.trendSub)),
        const SizedBox(height: Space.sm),
        Text(context.t(HrStats.turnover), style: Theme.of(context).textTheme.titleSmall),
        if (a.turnoverTenths case final n?) ...[
          _figure(_tenths(n), key: const ValueKey('stat-turnover')),
          if (a.turnoverDeltaTenths case final d?)
            Text(
              context.tf(HrStats.turnoverDelta, {
                'delta': d < 0 ? '−${_bare(-d)}' : (d > 0 ? '+${_bare(d)}' : _bare(0)),
                'month': _month(h.length > 1 ? h[h.length - 2].month : h.last.month),
              }),
              style: TextStyle(color: t.text2),
            ),
        ] else
          Quiet(context.t(HrStats.noTurnover)),
        const SizedBox(height: Space.sm),
        Text(context.t(HrStats.headcount), style: Theme.of(context).textTheme.titleSmall),
        if (h.length < 2)
          Quiet(context.t(HrStats.trendFirstPoint))
        else
          _bars([for (final p in h) (_month(p.month), p.value)]),
      ],
    );
  }
}
