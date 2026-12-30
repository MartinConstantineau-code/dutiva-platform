// Explicitly member-triggered bounded AI interpretation. Exact deterministic
// Activity facts remain the fallback and are rendered beside this surface.

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_bridge/economie.dart';
import 'package:dutiva_design/economie.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/economie.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'operation.dart';
import 'ui.dart';
import 'workspace.dart';

class AiInsightCard extends StatefulWidget {
  const AiInsightCard({super.key, required this.workspace});

  final Workspace workspace;

  @override
  State<AiInsightCard> createState() => _AiInsightCardState();
}

class _AiInsightCardState extends State<AiInsightCard> {
  AiInsightReport? _report;
  int? _reportRevision;
  bool _busy = false;
  bool _failed = false;

  Future<void> _generate() async {
    if (_busy) return;
    final timezone = await widget.workspace.core.deviceTimezone();
    if (!mounted || timezone == null || timezone.isEmpty) {
      setState(() => _failed = true);
      return;
    }
    final language = Localizations.localeOf(context).languageCode == 'fr' ? 'fr' : 'en';
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final report = await widget.workspace.core.aiGenerateInsight(
        AiInsightInput(
          operationId: newOperationId(),
          nowMs: DateTime.now().millisecondsSinceEpoch,
          timezone: timezone,
          language: language,
        ),
      );
      if (!mounted) return;
      setState(() => _report = report);
      await widget.workspace.reload();
      if (!mounted) return;
      setState(() => _reportRevision = widget.workspace.revision);
    } on Object {
      if (!mounted) return;
      setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _stance(BuildContext context, AiAffordabilityStance stance) => switch (stance) {
    AiAffordabilityStance.insufficientEvidence => context.t(EconomieCommon.aiStanceInsufficient),
    AiAffordabilityStance.cautious => context.t(EconomieCommon.aiStanceCautious),
    AiAffordabilityStance.pressure => context.t(EconomieCommon.aiStancePressure),
    AiAffordabilityStance.comfortable => context.t(EconomieCommon.aiStanceComfortable),
  };

  @override
  Widget build(BuildContext context) {
    if (AccessScope.of(context).focusMode) return const SizedBox.shrink();
    final settings = widget.workspace.aiSettings;
    final endpoint = settings?.endpoint;
    final consent = settings?.ownEndpointConsent == AiConsentState.given;
    final hasActivity = widget.workspace.recentTransactions.any(
      (row) =>
          const {EntryType.expense, EntryType.refund, EntryType.income}.contains(row.entryType),
    );
    final ready = endpoint != null && consent && hasActivity;
    final storedReport = _report;
    final report = storedReport != null && _reportRevision == widget.workspace.revision
        ? storedReport
        : null;
    final staleReport = storedReport != null && report == null;
    return EconomieCard(
      title: context.t(EconomieCommon.aiInsights),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!ready) ...[
            Text(context.t(EconomieCommon.aiNeedsSetupTitle)),
            const SizedBox(height: Space.xs),
            Quiet(
              endpoint == null
                  ? context.t(EconomieCommon.aiNeedsSetupBody)
                  : !consent
                  ? context.t(EconomieCommon.aiNeedsConsentBody)
                  : context.t(EconomieCommon.aiNeedsActivityBody),
            ),
          ] else ...[
            Row(
              children: [
                Icon(LucideIcons.sparkles, size: 18, color: EconomieTokens.of(context).signal),
                const SizedBox(width: Space.xs),
                Expanded(
                  child: Quiet(
                    context.tf(EconomieCommon.aiModelLabel, {
                      'model': endpoint.model,
                      'endpoint': endpoint.host,
                    }),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.sm),
            FilledButton.tonalIcon(
              key: const ValueKey('generate-ai-insight'),
              onPressed: _busy ? null : _generate,
              icon: _busy
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                    )
                  : const Icon(LucideIcons.sparkles, size: 18),
              label: Text(
                _busy
                    ? context.t(EconomieCommon.aiWorking)
                    : context.t(EconomieCommon.writeAiInterpretation),
              ),
            ),
          ],
          if (_failed) ...[
            const SizedBox(height: Space.sm),
            Quiet(context.t(EconomieCommon.aiGenerationFailed)),
          ],
          if (staleReport) ...[
            const SizedBox(height: Space.sm),
            Quiet(context.t(EconomieCommon.aiStaleBody)),
          ],
          if (report != null) ...[
            const SizedBox(height: Space.lg),
            Text(report.headline, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: Space.sm),
            _ExactFactsBesideAi(workspace: widget.workspace),
            const SizedBox(height: Space.sm),
            for (final observation in report.observations) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 7),
                    child: Icon(
                      LucideIcons.circle,
                      size: 6,
                      color: EconomieTokens.of(context).text2,
                    ),
                  ),
                  const SizedBox(width: Space.xs),
                  Expanded(child: Text(observation.text)),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(left: Space.lg, bottom: Space.xs),
                child: Wrap(
                  spacing: Space.xs,
                  runSpacing: Space.xs,
                  children: [
                    Quiet('${context.t(EconomieCommon.aiEvidenceLabel)}:'),
                    for (final key in observation.evidenceKeys)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: Space.xs, vertical: 2),
                        decoration: BoxDecoration(
                          border: Border.all(color: EconomieTokens.of(context).line),
                          borderRadius: BorderRadius.circular(Radii.pill),
                        ),
                        child: Text(key, style: Theme.of(context).textTheme.labelSmall),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: Space.sm),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(Space.md),
              decoration: BoxDecoration(
                color: EconomieTokens.of(context).raised,
                borderRadius: BorderRadius.circular(Radii.panel),
                border: Border.all(color: EconomieTokens.of(context).line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.t(EconomieCommon.aiProvisionalTitle),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: Space.xs),
                  Text(_stance(context, report.affordabilityStance)),
                  const SizedBox(height: Space.xs),
                  Quiet(context.t(EconomieCommon.aiProvisionalBody)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ExactFactsBesideAi extends StatefulWidget {
  const _ExactFactsBesideAi({required this.workspace});

  final Workspace workspace;

  @override
  State<_ExactFactsBesideAi> createState() => _ExactFactsBesideAiState();
}

class _ExactFactsBesideAiState extends State<_ExactFactsBesideAi> {
  ActivitySummaryReport? _summary;
  ActivityPaceReport? _pace;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final workspace = widget.workspace;
      final today = workspace.todayIso;
      final month = workspace.currentMonth;
      final timezone = await workspace.core.deviceTimezone();
      if (today == null || month == null || timezone == null || timezone.isEmpty) return;
      final summary = await workspace.core.activitySummary(
        ActivitySummaryInput(startOn: '$month-01', endOn: today, currency: 'CAD'),
      );
      final pace = await workspace.core.activityPace(
        ActivityPaceInput(
          nowMs: DateTime.now().millisecondsSinceEpoch,
          timezone: timezone,
          currency: 'CAD',
        ),
      );
      if (!mounted) return;
      setState(() {
        _summary = summary;
        _pace = pace;
      });
    } on Object {
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    if (summary == null) return const SizedBox.shrink();
    final pace = _pace;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Quiet(context.t(EconomieCommon.exactFactsBesideAi)),
        const SizedBox(height: Space.xs),
        Wrap(
          spacing: Space.xs,
          runSpacing: Space.xs,
          children: [
            Chip(
              label: Text(
                '${context.t(EconomieCommon.netSpendingLabel)}: '
                '${moneyText(context, summary.total.netExpenseMinor, summary.currency)}',
              ),
            ),
            Chip(
              label: Text(
                '${context.t(EconomieCommon.incomeLabel)}: '
                '${moneyText(context, summary.total.incomeMinor, summary.currency)}',
              ),
            ),
            if (pace != null)
              Chip(
                label: Text(
                  '${context.t(EconomieCommon.paceTitle)}: '
                  '${moneyText(context, pace.total.currentNetExpenseMinor, pace.currency)}',
                ),
              ),
            if (pace != null)
              Chip(
                label: Text(
                  '${context.t(EconomieCommon.paceProjectionLabel)}: '
                  '${moneyText(context, pace.total.projectedMonthNetExpenseMinor, pace.currency)}',
                ),
              ),
          ],
        ),
      ],
    );
  }
}
