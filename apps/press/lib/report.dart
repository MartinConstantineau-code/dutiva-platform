// The month's report (SURFACES.md, Signal): the core's arithmetic over what
// the desk recorded, one month at a time. Nothing is estimated and nothing
// comes from a model; an empty month shows its zeros.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/press.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'ui.dart';
import 'workspace.dart';

class ReportScreen extends StatefulWidget {
  const ReportScreen({super.key, required this.workspace, this.today});
  final Workspace workspace;

  /// Today, for a test.
  final DateTime? today;

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  late final String _today = dayOf(widget.today);
  late String _month = _today.substring(0, 7);
  PressReport? _report;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    final r = await widget.workspace.core.report(_month, _today);
    if (mounted) setState(() => _report = r);
  }

  @override
  Widget build(BuildContext context) {
    final r = _report;
    Widget line(String key, Msg label, int n) => Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.xs),
      child: Row(
        key: ValueKey(key),
        children: [
          Expanded(child: Text(context.t(label))),
          Text('$n', style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
        ],
      ),
    );
    return PressScreen(
      title: context.t(PressReportText.title),
      children: [
        Quiet(context.t(PressReportText.from)),
        const SizedBox(height: Space.md),
        if (r == null)
          const Center(child: CircularProgressIndicator.adaptive())
        else ...[
          Choice(
            'report-month',
            PressReportText.month,
            r.month,
            {
              for (final m in r.months)
                m: Msg(formatMonth('$m-01', french: false), formatMonth('$m-01', french: true)),
            },
            (v) {
              if (v == null) return;
              Feel.selection();
              setState(() => _month = v);
              _read();
            },
          ),
          PressCard(
            title: context.t(PressReportText.coverage),
            children: [
              line('report-coverage', PressReportText.items, r.coverage),
              line('report-positive', PressSignal.tones['positive']!, r.positive),
              line('report-neutral', PressSignal.tones['neutral']!, r.neutral),
              line('report-negative', PressSignal.tones['negative']!, r.negative),
              if (r.topOutlets.isNotEmpty) ...[
                const SizedBox(height: Space.sm),
                Quiet(context.t(PressReportText.topOutlets)),
                for (final o in r.topOutlets)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: Space.xs),
                    child: Row(
                      children: [
                        Expanded(child: Text(o.name)),
                        Text(
                          '${o.count}',
                          style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ),
          PressCard(
            children: [line('report-content', PressReportText.content, r.contentPublished)],
          ),
          PressCard(
            title: context.t(PressReportText.campaigns),
            children: [
              for (final (s, n) in [
                ('draft', r.campaignsDraft),
                ('active', r.campaignsActive),
                ('paused', r.campaignsPaused),
                ('done', r.campaignsDone),
              ])
                line('report-campaigns-$s', PressCampaigns.statuses[s]!, n),
            ],
          ),
          PressCard(
            title: context.t(PressReportText.search),
            children: [
              line('report-keywords', PressReportText.checked, r.keywordsChecked),
              line('report-up', PressReportText.better, r.keywordsUp),
              line('report-down', PressReportText.worse, r.keywordsDown),
              line('report-flat', PressReportText.flat, r.keywordsFlat),
            ],
          ),
          PressCard(
            title: context.t(PressReportText.answers),
            children: [
              line('report-prompts', PressReportText.checked, r.promptsChecked),
              for (final (s, n) in [
                ('cited', r.promptsCited),
                ('mentioned', r.promptsMentioned),
                ('absent', r.promptsAbsent),
              ])
                line('report-prompts-$s', PressAnswers.results[s]!, n),
              line('report-auto', PressReportText.bySweep, r.promptsAuto),
              line('report-manual', PressReportText.byPeople, r.promptsManual),
            ],
          ),
        ],
      ],
    );
  }
}
