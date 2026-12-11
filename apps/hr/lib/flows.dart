// Guided workflows and knowledge (ADR-0020). A run asks one thing at a
// time; the core's engine decides where each answer leads, computes a
// calculator's figures and a scored run's band, and keeps the run on this
// device. An ending names the templates that make it official, opened in
// Documents. Knowledge: the guides, the short articles, and the law
// changes Dutiva noticed, a machine's summary marked as one.

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/hr.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import 'adaptive.dart';
import 'core_port.dart';
import 'screens.dart';
import 'sign_in.dart' show FormError;
import 'hr_places.dart';
import 'workspace.dart';

String _lang(BuildContext context) => context.isFrench ? 'fr' : 'en';

Widget _page(BuildContext context, String title, List<Widget> children) =>
    DutivaPage(title: title, padding: const EdgeInsets.all(Space.lg), children: children);

class WorkflowsScreen extends StatefulWidget {
  const WorkflowsScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<WorkflowsScreen> createState() => _WorkflowsScreenState();
}

class _WorkflowsScreenState extends State<WorkflowsScreen> {
  List<HrFlowRun> _runs = const [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  Future<void> _load() async {
    final runs = await widget.workspace.core.flowRuns(_lang(context));
    if (mounted) setState(() => _runs = runs);
  }

  Future<void> _open(Future<HrFlowRun> run) async {
    final r = await run;
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FlowRunScreen(workspace: widget.workspace, first: r),
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final lang = _lang(context);
    final t = DutivaTokens.of(context);
    final all = widget.workspace.core.flows(lang);
    Widget tile(HrFlowSummary f) => ListTile(
      key: ValueKey('flow-${f.slug}'),
      contentPadding: EdgeInsets.zero,
      title: Text(f.title),
      subtitle: Text(
        '${context.tf(HrFlows.minutes, {'n': '${f.estMinutes}'})} · ${f.jurisdictions.join(' / ')}',
        style: TextStyle(color: t.text2),
      ),
      trailing: Icon(LucideIcons.chevronRight, color: t.text3),
      onTap: () => _open(widget.workspace.core.flowStart(f.slug, lang)),
    );
    return _page(context, context.t(HrCommon.workflows), [
      Semantics(
        header: true,
        child: Text(context.t(HrFlows.title), style: Theme.of(context).textTheme.headlineSmall),
      ),
      const SizedBox(height: Space.sm),
      Quiet(context.t(HrFlows.intro)),
      const SizedBox(height: Space.md),
      if (_runs.isNotEmpty)
        HrCard(
          title: context.t(HrFlows.inProgress),
          children: [
            CappedList(
              count: _runs.length,
              cap: 3,
              toggleKey: 'flow-runs-cap',
              row: (i) {
                final r = _runs[i];
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(r.title),
                  subtitle: Text(r.complete ? context.t(HrFlows.complete) : '${r.progress} %'),
                  onTap: () => _open(widget.workspace.core.flowRun(r.id, lang)),
                );
              },
              showAllLabel: () => context.tf(HrCommon.showAll, {'n': '${_runs.length}'}),
              showFewerLabel: context.t(HrCommon.showFewer),
            ),
          ],
        ),
      Builder(
        builder: (context) {
          final calculators = [for (final f in all.where((f) => f.calculator)) f];
          final guided = [for (final f in all.where((f) => !f.calculator)) f];
          Widget capped(List<HrFlowSummary> flows, String key) => CappedList(
            count: flows.length,
            cap: 3,
            toggleKey: key,
            row: (i) => tile(flows[i]),
            showAllLabel: () => context.tf(HrCommon.showAll, {'n': '${flows.length}'}),
            showFewerLabel: context.t(HrCommon.showFewer),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              HrCard(
                title: context.t(HrFlows.calculators),
                children: [capped(calculators, 'flow-calculators-cap')],
              ),
              HrCard(
                title: context.t(HrFlows.guided),
                children: [capped(guided, 'flow-guided-cap')],
              ),
            ],
          );
        },
      ),
      Quiet(context.t(HrCommon.disclaimer)),
    ]);
  }
}

class FlowRunScreen extends StatefulWidget {
  const FlowRunScreen({super.key, required this.workspace, required this.first});
  final Workspace workspace;
  final HrFlowRun first;

  @override
  State<FlowRunScreen> createState() => _FlowRunScreenState();
}

class _FlowRunScreenState extends State<FlowRunScreen> {
  late HrFlowRun _run = widget.first;
  final _number = TextEditingController();
  Msg? _error;

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  Future<void> _go(Future<HrFlowRun> next) async {
    try {
      final r = await next;
      Feel.selection();
      _number.clear();
      setState(() {
        _run = r;
        _error = null;
      });
    } on Failure {
      setState(() => _error = HrFlows.badNumber);
    }
  }

  void _answer(String? answer) =>
      _go(widget.workspace.core.flowAnswer(_run.id, answer, _lang(context)));

  Widget _ending(BuildContext context, HrFlowStep s) {
    final t = DutivaTokens.of(context);
    final french = context.isFrench;
    final lang = _lang(context);
    final templates = widget.workspace.core.templates(lang, widget.workspace.headcount, false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final l in s.lines)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.sm),
            child: Row(
              children: [
                Expanded(child: Text(l.label)),
                Text(
                  l.amount != null ? formatMoney(l.amount!, 'CAD', french: french) : l.value,
                  style: dataStyle(size: TypeScale.dataLarge, color: t.text1),
                ),
              ],
            ),
          ),
        if (s.percent case final p?)
          Text(
            context.tf(HrFlows.score, {'n': '$p'}),
            key: const ValueKey('flow-score'),
            style: dataStyle(size: TypeScale.dataLarge, color: t.text1),
          ),
        for (final d in s.domains) Quiet('${d.domain}: ${d.total} / ${d.max}'),
        if (s.documents.isNotEmpty) ...[
          const SizedBox(height: Space.md),
          Text(context.t(HrFlows.makeOfficial), style: Theme.of(context).textTheme.titleSmall),
          for (final tid in s.documents)
            if (templates.where((x) => x.tid == tid).firstOrNull case final x?)
              ListTile(
                key: ValueKey('flow-doc-$tid'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(LucideIcons.fileText),
                title: Text(x.name),
                subtitle: Text(tid),
                onTap: () => Navigator.of(context).push(templateRoute(widget.workspace, x)),
              ),
        ],
        if (s.noDocument != null) ...[const SizedBox(height: Space.md), Quiet(s.noDocument!)],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = _run.step;
    final t = DutivaTokens.of(context);
    final ending = _run.complete;
    final risky = s.tone == 'caution' || s.tone == 'risk';
    return _page(context, _run.title, [
      MeasureBar(
        label: context.t(HrFlows.inProgress),
        value: formatPct('${_run.progress}', french: context.isFrench),
        fraction: _run.progress / 100,
      ),
      const SizedBox(height: Space.md),
      HrCard(
        care: ending && risky,
        title: s.title,
        children: [
          Text(s.body),
          if (s.caution != null) ...[
            const SizedBox(height: Space.sm),
            Text('${context.t(HrFlows.watch)}: ${s.caution}', style: TextStyle(color: t.warn)),
          ],
          const SizedBox(height: Space.md),
          for (final p in s.points)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(LucideIcons.check, size: 16, color: t.signal),
                  const SizedBox(width: Space.sm),
                  Expanded(child: Text(p)),
                ],
              ),
            ),
          if (s.kind == 'choice')
            for (final o in s.options)
              Padding(
                padding: const EdgeInsets.only(bottom: Space.sm),
                child: OutlinedButton(
                  key: ValueKey('option-${o.id}'),
                  style: OutlinedButton.styleFrom(alignment: Alignment.centerLeft),
                  onPressed: () => _answer(o.id),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: Space.sm),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [Text(o.label), if (o.detail != null) Quiet(o.detail!)],
                    ),
                  ),
                ),
              ),
          if (s.kind == 'input') ...[
            TextField(
              key: const ValueKey('flow-number'),
              controller: _number,
              keyboardType: TextInputType.numberWithOptions(decimal: s.decimal),
              decoration: InputDecoration(labelText: s.label, suffixText: s.unit),
              onSubmitted: _answer,
            ),
            if (_error != null) FormError(context.t(_error!)),
            const SizedBox(height: Space.sm),
            FilledButton(
              key: const ValueKey('flow-enter'),
              onPressed: () => _answer(_number.text),
              child: Text(context.t(HrFlows.enter)),
            ),
          ],
          if (s.kind == 'task')
            FilledButton(
              key: const ValueKey('flow-continue'),
              onPressed: () => _answer(null),
              child: Text(context.t(HrFlows.continueStep)),
            ),
          if (ending) _ending(context, s),
        ],
      ),
      // Wraps on a phone: the French labels are wider than a row.
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: Space.sm,
        children: [
          if (_run.canBack)
            TextButton.icon(
              key: const ValueKey('flow-back'),
              onPressed: () => _go(widget.workspace.core.flowBack(_run.id, _lang(context))),
              icon: const Icon(LucideIcons.arrowLeft),
              label: Text(context.t(HrFlows.back)),
            ),
          TextButton(
            onPressed: () async {
              await widget.workspace.core.forgetFlowRun(_run.id);
              if (context.mounted) Navigator.of(context).pop();
            },
            child: Text(context.t(HrFlows.forget)),
          ),
        ],
      ),
      if (_run.answered.length > 1)
        HrCard(
          title: context.t(HrFlows.yourPath),
          children: [
            for (final a in _run.answered.take(_run.answered.length - 1))
              Quiet(a.answer == null ? a.step : '${a.step}: ${a.answer}'),
          ],
        ),
      Quiet(context.t(HrCommon.disclaimer)),
    ]);
  }
}

class KnowledgeScreen extends StatefulWidget {
  const KnowledgeScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<KnowledgeScreen> createState() => _KnowledgeScreenState();
}

class _KnowledgeScreenState extends State<KnowledgeScreen> {
  List<HrLawUpdate> _laws = const [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    widget.workspace.core.lawUpdates(_lang(context)).then((l) {
      if (mounted) setState(() => _laws = l);
    });
  }

  @override
  Widget build(BuildContext context) {
    final lang = _lang(context);
    final t = DutivaTokens.of(context);
    final all = widget.workspace.core.guides(lang);
    return _page(context, context.t(HrCommon.knowledge), [
      Semantics(
        header: true,
        child: Text(
          context.t(HrFlows.knowledgeTitle),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
      ),
      const SizedBox(height: Space.md),
      HrCard(
        title: context.t(HrFlows.guides),
        children: [
          Builder(
            builder: (context) {
              final guides = [for (final g in all.where((g) => g.guide)) g];
              return CappedList(
                count: guides.length,
                cap: 3,
                toggleKey: 'knowledge-guides-cap',
                row: (i) {
                  final g = guides[i];
                  return ListTile(
                    key: ValueKey('guide-${g.slug}'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(g.title),
                    subtitle: Text(
                      '${g.tag} · '
                      '${context.tf(HrFlows.readingMinutes, {'n': '${g.readingMinutes ?? 1}'})}',
                      style: TextStyle(color: t.text2),
                    ),
                    trailing: Icon(LucideIcons.chevronRight, color: t.text3),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => GuideScreen(workspace: widget.workspace, slug: g.slug),
                      ),
                    ),
                  );
                },
                showAllLabel: () => context.tf(HrCommon.showAll, {'n': '${guides.length}'}),
                showFewerLabel: context.t(HrCommon.showFewer),
              );
            },
          ),
        ],
      ),
      HrCard(
        title: context.t(HrFlows.articles),
        children: [
          Builder(
            builder: (context) {
              final articles = [for (final a in all.where((g) => !g.guide)) a];
              return CappedList(
                count: articles.length,
                cap: 3,
                toggleKey: 'knowledge-articles-cap',
                row: (i) {
                  final a = articles[i];
                  return ExpansionTile(
                    expansionAnimationStyle: motionStyle(context),
                    tilePadding: EdgeInsets.zero,
                    title: Text(a.title),
                    subtitle: Text(a.tag, style: TextStyle(color: t.text2)),
                    children: [Align(alignment: Alignment.centerLeft, child: Text(a.summary))],
                  );
                },
                showAllLabel: () => context.tf(HrCommon.showAll, {'n': '${articles.length}'}),
                showFewerLabel: context.t(HrCommon.showFewer),
              );
            },
          ),
        ],
      ),
      HrCard(
        title: context.t(HrFlows.lawChanges),
        children: [
          if (_laws.isEmpty) Quiet(context.t(HrFlows.lawEmpty)),
          if (_laws.isNotEmpty)
            CappedList(
              count: _laws.length,
              cap: 3,
              toggleKey: 'knowledge-laws-cap',
              row: (i) {
                final l = _laws[i];
                return Padding(
                  padding: const EdgeInsets.only(bottom: Space.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${l.lawName} · ${l.jurisdiction}',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      if (l.detectedAt != null) Quiet(l.detectedAt!.substring(0, 10)),
                      if (l.summary != null) Text(l.summary!),
                      if (l.machine)
                        Text(context.t(HrFlows.machine), style: TextStyle(color: t.warn)),
                      TextButton.icon(
                        onPressed: () => launchUrl(Uri.parse(l.url)),
                        icon: const Icon(LucideIcons.externalLink),
                        label: Text(context.t(HrFlows.readSource)),
                      ),
                    ],
                  ),
                );
              },
              showAllLabel: () => context.tf(HrCommon.showAll, {'n': '${_laws.length}'}),
              showFewerLabel: context.t(HrCommon.showFewer),
            ),
        ],
      ),
      Quiet(context.t(HrCommon.disclaimer)),
    ]);
  }
}

class GuideScreen extends StatelessWidget {
  const GuideScreen({super.key, required this.workspace, required this.slug});
  final Workspace workspace;
  final String slug;

  @override
  Widget build(BuildContext context) {
    final lang = _lang(context);
    final t = DutivaTokens.of(context);
    final g = workspace.core.guide(slug, lang);
    final flows = workspace.core.flows(lang);
    return _page(context, g.summary.title, [
      Quiet(g.summary.summary),
      const SizedBox(height: Space.md),
      for (final s in g.sections)
        HrCard(
          title: s.heading,
          children: [
            for (final b in s.blocks)
              Padding(
                padding: const EdgeInsets.only(bottom: Space.sm),
                child: switch (b.kind) {
                  'list' => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [for (final i in b.items) Text('•  $i')],
                  ),
                  'contrast' => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${context.t(HrFlows.instead)}: ${b.instead}',
                        style: TextStyle(color: t.signal),
                      ),
                      Text(
                        '${context.t(HrFlows.notThis)}: ${b.notThis}',
                        style: TextStyle(color: t.text3),
                      ),
                    ],
                  ),
                  _ => Text(b.text ?? ''),
                },
              ),
          ],
        ),
      if (g.notes.isNotEmpty)
        HrCard(
          title: context.t(HrFlows.notes),
          children: [for (final n in g.notes) Text('${n.jurisdiction}: ${n.text}')],
        ),
      if (g.relatedFlows.isNotEmpty)
        HrCard(
          title: context.t(HrFlows.related),
          children: [
            for (final slug in g.relatedFlows)
              if (flows.where((f) => f.slug == slug).firstOrNull case final f?)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(LucideIcons.route),
                  title: Text(f.title),
                  onTap: () async {
                    final run = await workspace.core.flowStart(slug, lang);
                    if (!context.mounted) return;
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => FlowRunScreen(workspace: workspace, first: run),
                      ),
                    );
                  },
                ),
          ],
        ),
      Quiet(context.t(HrCommon.disclaimer)),
    ]);
  }
}
