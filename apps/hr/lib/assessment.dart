// A candidate's assessment (ADR-0020): the evidence screening, the work
// sample, the defense interview and the five authenticity scores, as the
// web's candidate page shows them. They are the server's (rule 3): this
// screen only reads them, and says that a person makes the decision.

import 'package:dutiva_design/copy_text.dart';
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/hr.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'screens.dart';
import 'sections.dart';
import 'workspace.dart';

class AssessmentScreen extends StatefulWidget {
  const AssessmentScreen({
    super.key,
    required this.workspace,
    required this.candidateId,
    required this.name,
  });
  final Workspace workspace;
  final String candidateId;
  final String name;

  @override
  State<AssessmentScreen> createState() => _AssessmentScreenState();
}

class _AssessmentScreenState extends State<AssessmentScreen> {
  HrAssessment? _a;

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
    final a = await widget.workspace.core.candidateAssessment(widget.candidateId);
    if (mounted) setState(() => _a = a);
  }

  @override
  Widget build(BuildContext context) {
    final a = _a;
    final tabs = [
      HrHiring.tabEvidence,
      HrHiring.tabWorkSample,
      HrHiring.tabInterview,
      HrHiring.tabScores,
    ];
    return DefaultTabController(
      length: tabs.length,
      child: DutivaPage(
        title: '${context.t(HrHiring.assessment)} · ${widget.name}',
        bottom: TabBar(
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [for (final t in tabs) Tab(text: context.t(t))],
        ),
        body: a == null
            ? const Center(child: CircularProgressIndicator.adaptive())
            : !widget.workspace.writes
            ? _page([
                HrCard(children: [Quiet(context.t(HrHiring.adminsOnly))]),
              ])
            : TabBarView(
                children: [
                  _page(_screening(a.screening)),
                  _page(_workSample(a.workSample)),
                  _page(_interview(a.interview)),
                  _page(_scores(a.scores)),
                ],
              ),
      ),
    );
  }

  Widget _page(List<Widget> children) => SelectionArea(
    child: ListView(
      padding: const EdgeInsets.all(Space.lg),
      children: [
        Quiet(context.t(HrHiring.assessmentNote)),
        const SizedBox(height: Space.md),
        ...children,
      ],
    ),
  );

  String _l(String code) => context.t(HrHiring.level(code));

  Widget _row(Msg label, String value, {Key? key, Color? color}) => Padding(
    padding: const EdgeInsets.only(bottom: Space.xs),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(context.t(label))),
        const SizedBox(width: Space.sm),
        Flexible(
          child: Text(
            value,
            key: key,
            textAlign: TextAlign.end,
            style: TextStyle(color: color),
          ),
        ),
      ],
    ),
  );

  Widget _para(String text) => Padding(
    padding: const EdgeInsets.only(bottom: Space.sm),
    child: CopyableText(text),
  );

  Widget _lines(Msg title, List<HrDataLine> lines) => HrCard(
    title: context.t(title),
    children: [
      CappedList(
        count: lines.length,
        cap: 3,
        toggleKey: 'assessment-lines-${title.en}-cap',
        row: (i) {
          final l = lines[i];
          return Padding(
            padding: const EdgeInsets.only(bottom: Space.xs),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${l.key}: ',
                    style: TextStyle(color: DutivaTokens.of(context).text2),
                  ),
                  TextSpan(text: l.value),
                ],
              ),
            ),
          );
        },
        showAllLabel: () => context.tf(HrCommon.showAll, {'n': '${lines.length}'}),
        showFewerLabel: context.t(HrCommon.showFewer),
      ),
    ],
  );

  List<Widget> _none(Msg title) => [
    HrCard(title: context.t(title), children: [Quiet(context.t(HrHiring.notYet))]),
  ];

  Msg _quality(String q) => switch (q) {
    'high' => HrHiring.qualityHigh,
    'medium' => HrHiring.qualityMedium,
    'low' => HrHiring.qualityLow,
    _ => HrHiring.qualityGeneric,
  };

  List<Widget> _screening(HrScreening? s) {
    if (s == null) return _none(HrHiring.evidenceEmpty);
    final t = DutivaTokens.of(context);
    Widget claim(HrClaim c) => Padding(
      padding: const EdgeInsets.only(bottom: Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(c.claim, style: Theme.of(context).textTheme.titleSmall),
          Text('${context.t(HrHiring.evidence)}: ${c.evidence}'),
          if (c.metrics.isNotEmpty) Text(c.metrics.join(' · '), style: dataStyle()),
          Text(
            [_l(c.confidence), if (c.quality.isNotEmpty) _l(c.quality)].join(' · '),
            style: TextStyle(color: t.text2),
          ),
          if (c.missing case final m?) Text(m, style: TextStyle(color: t.warn)),
        ],
      ),
    );
    return [
      HrCard(
        title: context.t(HrHiring.evidenceTitle),
        children: [
          Quiet(context.t(HrHiring.evidenceDescription)),
          const SizedBox(height: Space.sm),
          Text(
            context.t(_quality(s.evidenceQuality)),
            key: const ValueKey('evidence-quality'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          _row(HrHiring.evidenceConfidence, _l(s.confidence)),
          if (s.missingInfo.isNotEmpty) ...[
            const SizedBox(height: Space.sm),
            Text(context.t(HrHiring.missing), style: Theme.of(context).textTheme.titleSmall),
            CappedList(
              count: s.missingInfo.length,
              cap: 3,
              toggleKey: 'assessment-missing-cap',
              row: (i) => Text('· ${s.missingInfo[i]}', style: TextStyle(color: t.warn)),
              showAllLabel: () => context.tf(HrCommon.showAll, {'n': '${s.missingInfo.length}'}),
              showFewerLabel: context.t(HrCommon.showFewer),
            ),
          ],
        ],
      ),
      if (s.experience.isNotEmpty)
        HrCard(
          title: context.t(HrHiring.experience),
          children: [
            CappedList(
              count: s.experience.length,
              cap: 3,
              toggleKey: 'assessment-experience-cap',
              row: (i) => claim(s.experience[i]),
              showAllLabel: () => context.tf(HrCommon.showAll, {'n': '${s.experience.length}'}),
              showFewerLabel: context.t(HrCommon.showFewer),
            ),
          ],
        ),
      HrCard(
        title: context.t(HrHiring.scope),
        children: [
          for (final v in [s.teamSize, s.scale, s.complexity])
            if (v.isNotEmpty) _para(v),
          Text(_l(s.scopeConfidence), style: TextStyle(color: t.text2)),
        ],
      ),
      if (s.outcomes.isNotEmpty)
        HrCard(
          title: context.t(HrHiring.outcomes),
          children: [
            CappedList(
              count: s.outcomes.length,
              cap: 3,
              toggleKey: 'assessment-outcomes-cap',
              row: (i) => claim(s.outcomes[i]),
              showAllLabel: () => context.tf(HrCommon.showAll, {'n': '${s.outcomes.length}'}),
              showFewerLabel: context.t(HrCommon.showFewer),
            ),
          ],
        ),
      if (s.skills.isNotEmpty)
        HrCard(
          title: context.t(HrHiring.skills),
          children: [
            CappedList(
              count: s.skills.length,
              cap: 3,
              toggleKey: 'assessment-skills-cap',
              row: (i) {
                final k = s.skills[i];
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(k.skill),
                  subtitle: Text(k.evidence),
                  trailing: Text(
                    [
                      _l(k.proficiency),
                      context.t(k.demonstrated ? HrHiring.yes : HrHiring.no),
                    ].join(' · '),
                  ),
                );
              },
              showAllLabel: () => context.tf(HrCommon.showAll, {'n': '${s.skills.length}'}),
              showFewerLabel: context.t(HrCommon.showFewer),
            ),
          ],
        ),
      HrCard(
        title: context.t(HrHiring.trajectory),
        children: [
          Text(_l(s.progression), style: Theme.of(context).textTheme.titleSmall),
          if (s.trajectoryEvidence.isNotEmpty) _para(s.trajectoryEvidence),
          if (s.learning.isNotEmpty) _para(s.learning),
          Text(_l(s.trajectoryConfidence), style: TextStyle(color: t.text2)),
        ],
      ),
      HrCard(
        title: context.t(HrHiring.domain),
        children: [
          Text(
            [s.domain, _l(s.domainLevel)].where((x) => x.isNotEmpty).join(' · '),
            style: Theme.of(context).textTheme.titleSmall,
          ),
          if (s.domainEvidence.isNotEmpty) _para(s.domainEvidence),
          Text(_l(s.domainConfidence), style: TextStyle(color: t.text2)),
        ],
      ),
    ];
  }

  String _when(String? at) => at == null ? '' : formatWhen(at, french: context.isFrench);

  List<Widget> _workSample(HrWorkSample? w) {
    if (w == null) return _none(HrHiring.workSampleEmpty);
    final t = DutivaTokens.of(context);
    return [
      HrCard(
        title: context.t(HrHiring.workSampleTitle),
        children: [
          _row(HrHiring.status, _l(w.status), key: const ValueKey('work-status')),
          _row(HrHiring.format, _l(w.assessmentType)),
          _row(HrHiring.aiAllowed, context.t(w.aiAllowed ? HrHiring.yes : HrHiring.no)),
          _row(
            HrHiring.aiDetected,
            context.t(w.aiDetected ? HrHiring.yes : HrHiring.no),
            key: const ValueKey('work-ai'),
            color: w.aiDetected && !w.aiAllowed ? t.warn : null,
          ),
          if (w.timeTaken case final x?) _row(HrHiring.timeTaken, x),
          if (w.assigned != null) _row(HrHiring.assigned, _when(w.assigned)),
        ],
      ),
      HrCard(title: context.t(HrHiring.scenario), children: [_para(w.scenario)]),
      HrCard(title: context.t(HrHiring.submission), children: [_para(w.submission)]),
      if (w.evaluation.isNotEmpty) _lines(HrHiring.evaluation, w.evaluation),
    ];
  }

  List<Widget> _interview(HrInterview? i) {
    if (i == null) return _none(HrHiring.interviewEmpty);
    return [
      HrCard(
        title: context.t(HrHiring.interviewTitle),
        children: [
          Quiet(context.t(HrHiring.interviewDescription)),
          const SizedBox(height: Space.sm),
          _row(HrHiring.status, _l(i.status), key: const ValueKey('interview-status')),
          _row(HrHiring.format, _l(i.format)),
          _row(HrHiring.scheduled, _when(i.scheduled)),
          if (i.interviewers.isNotEmpty) _row(HrHiring.interviewers, i.interviewers.join(', ')),
        ],
      ),
      if (i.conversation.isNotEmpty) _lines(HrHiring.conversation, i.conversation),
      if (i.assessment.isNotEmpty) _lines(HrHiring.interviewAssessment, i.assessment),
    ];
  }

  List<Widget> _scores(HrAuthenticity? s) {
    if (s == null) return _none(HrHiring.scoresEmpty);
    final t = DutivaTokens.of(context);
    Color tone(String level) => switch (level) {
      'high' => t.pos,
      'low' || 'insufficient' => t.warn,
      _ => t.text1,
    };
    Widget score(Msg name, Msg question, String level, String key) => ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(context.t(name)),
      subtitle: Text(context.t(question)),
      trailing: Text(
        _l(level),
        key: ValueKey('score-$key'),
        style: TextStyle(color: tone(level), fontWeight: FontWeight.w600),
      ),
    );
    return [
      HrCard(
        title: context.t(HrHiring.scoresTitle),
        children: [
          Quiet(context.t(HrHiring.scoresDescription)),
          const SizedBox(height: Space.sm),
          _row(
            HrHiring.overall,
            _l(s.overall),
            key: const ValueKey('score-overall'),
            color: tone(s.overall),
          ),
          score(
            HrHiring.qualification,
            HrHiring.qualificationDesc,
            s.qualification,
            'qualification',
          ),
          score(HrHiring.evidenceScore, HrHiring.evidenceDesc, s.evidence, 'evidence'),
          score(HrHiring.capability, HrHiring.capabilityDesc, s.capability, 'capability'),
          score(HrHiring.reasoning, HrHiring.reasoningDesc, s.reasoning, 'reasoning'),
          score(HrHiring.motivation, HrHiring.motivationDesc, s.motivation, 'motivation'),
          if (s.updated != null) Quiet(_when(s.updated)),
        ],
      ),
      if (s.explanations.isNotEmpty) _lines(HrHiring.overall, s.explanations),
    ];
  }
}
