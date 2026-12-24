// Watch (ADR-0024, decision 3): the one-glance console. Today's mark and
// its band, what changed in a day, the sweep's heartbeat, the triage queue
// and the review inbox, all from stored rows (the core's
// `sentinel_watch_summary`). Before the first mark it says how one gets
// made; it never shows a made-up score, and a clean board says "nothing
// detected", never "safe".

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/sentinel.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'assistant.dart';
import 'core_port.dart';
import 'findings.dart';
import 'settings.dart';
import 'ui.dart';
import 'vigil.dart';
import 'workspace.dart';

class WatchScreen extends StatefulWidget {
  const WatchScreen({super.key, required this.workspace, required this.prefs});
  final Workspace workspace;
  final Prefs prefs;

  @override
  State<WatchScreen> createState() => _WatchScreenState();
}

class _WatchScreenState extends State<WatchScreen> {
  SentinelWatchSummary? _summary;
  bool _running = false;

  @override
  void initState() {
    super.initState();
    widget.workspace.addListener(_read);
    _read();
  }

  @override
  void dispose() {
    widget.workspace.removeListener(_read);
    super.dispose();
  }

  Future<void> _read() async {
    final w = widget.workspace;
    final s = await w.core.watchSummary(w.clock.toUtc().toIso8601String());
    if (mounted) setState(() => _summary = s);
  }

  Future<void> _run() async {
    setState(() => _running = true);
    final w = widget.workspace;
    final ok = await attempt(context, w, () => w.core.runChecks());
    if (!mounted) return;
    setState(() => _running = false);
    if (ok) say(context, SentinelFindings.ran);
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final s = _summary;
    final t = DutivaTokens.of(context);
    final access = AccessScope.of(context);
    final mark = s?.mark;
    final openCount = s?.openBySeverity.fold<int>(0, (a, b) => a + b) ?? 0;
    final queue = [
      for (final f in w.findings)
        if (f.status == 'new' || f.status == 'reopened') f,
    ];
    Widget count(String key, Msg label, int n) => Expanded(
      child: Semantics(
        container: true,
        child: Column(
          key: ValueKey(key),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$n',
              style: Theme.of(context).textTheme.headlineMedium
                  ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
            Quiet(context.t(label)),
          ],
        ),
      ),
    );
    return SentinelPage(
      title: w.active?.name ?? context.t(SentinelCommon.watch),
      actions: [
        VigilButton(workspace: w),
        IconButton(
          key: const ValueKey('open-settings'),
          tooltip: context.t(SentinelCommon.settings),
          icon: const Icon(LucideIcons.settings),
          onPressed: () => open(context, SettingsScreen(workspace: w, prefs: widget.prefs)),
        ),
      ],
      children: [
        Quiet(context.t(SentinelFindings.watchIntro)),
        if (w.notice case final n?) ...[
          const SizedBox(height: Space.sm),
          Text(
            context.t(n),
            key: const ValueKey('notice'),
            style: TextStyle(color: t.warn),
          ),
        ],
        const SizedBox(height: Space.md),
        // Vigil's help (ADR-0034): asked once the estate has something in
        // it (not in focus), then what it prepared, waiting for the member.
        if ((w.assets.isNotEmpty || w.findings.isNotEmpty) &&
            !access.focusMode &&
            w.agent?.chosen == false) ...[
          AgentQuestion(host: w, look: sentinelLook),
          const SizedBox(height: Space.md),
        ],
        if (w.proposals.isNotEmpty) ...[
          AgentSuggestions(host: w, look: sentinelLook),
          const SizedBox(height: Space.md),
        ],
        SentinelCard(
          title: context.t(SentinelFindings.posture),
          trailing: mark == null
              ? null
              : StatusChip(mark.band, SentinelFindings.bands[mark.band] ?? SentinelCommon.none),
          children: [
            if (mark == null)
              Quiet(context.t(SentinelFindings.noMark))
            else ...[
              Text(
                context.tf(SentinelFindings.score, {'score': '${mark.score}'}),
                key: const ValueKey('score'),
                style: Theme.of(context).textTheme.headlineMedium
                    ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
              ),
              if (s?.previousScore case final p?)
                Quiet(
                  context.tf(SentinelFindings.change, {
                    'delta': mark.score >= p ? '+${mark.score - p}' : '${mark.score - p}',
                  }),
                ),
              if (openCount == 0) ...[
                const SizedBox(height: Space.sm),
                Quiet(context.t(SentinelFindings.nothingDetected)),
              ],
            ],
          ],
        ),
        if (s != null && !access.hideCounts && !access.focusMode)
          SentinelCard(
            title: context.t(SentinelFindings.changed),
            children: [
              Row(
                children: [
                  count('count-new', SentinelFindings.newToday, s.newToday),
                  count('count-reopened', SentinelFindings.reopened, s.reopened),
                  count('count-resolved', SentinelFindings.resolvedToday, s.resolvedToday),
                ],
              ),
              const SizedBox(height: Space.md),
              Row(
                children: [
                  count(
                    'count-expiring',
                    SentinelFindings.expiring,
                    s.attestationsExpiring + s.riskAcceptsExpiring,
                  ),
                  count('count-unverified', SentinelFindings.unverified, s.unverifiedAssets),
                  const Expanded(child: SizedBox.shrink()),
                ],
              ),
            ],
          ),
        SentinelCard(
          children: [
            if (s?.lastRunAt case final at?)
              Quiet(context.tf(SentinelFindings.lastSweep, {'when': when(context, at)}))
            else
              Quiet(context.t(SentinelFindings.noSweep)),
            if (s != null && s.heartbeatLate && s.lastRunAt != null) ...[
              const SizedBox(height: Space.xs),
              Text(
                context.t(SentinelFindings.heartbeatLate),
                key: const ValueKey('heartbeat-late'),
                style: TextStyle(color: t.warn),
              ),
            ],
            const SizedBox(height: Space.md),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                key: const ValueKey('run-checks'),
                onPressed: _running ? null : _run,
                icon: const Icon(LucideIcons.play),
                label: Text(context.t(SentinelFindings.runChecks)),
              ),
            ),
          ],
        ),
        SentinelCard(
          title: context.t(SentinelFindings.queue),
          children: [
            if (queue.isEmpty)
              Quiet(context.t(SentinelFindings.queueEmpty))
            else
              for (final f in queue.take(8)) FindingTile(workspace: w, finding: f),
          ],
        ),
        if (!access.focusMode)
          SentinelCard(
            title: context.t(SentinelFindings.review),
            children: [
              if (w.reviewQueue.isEmpty)
                Quiet(
                  context.t(
                    w.suggestions.isEmpty
                        ? SentinelFindings.reviewEmpty
                        : SentinelFindings.reviewInSuggestions,
                  ),
                )
              else
                for (final sg in w.reviewQueue) _Suggestion(workspace: w, suggestion: sg),
            ],
          ),
        Quiet(context.t(SentinelCommon.disclaimer)),
      ],
    );
  }
}

class _Suggestion extends StatelessWidget {
  const _Suggestion({required this.workspace, required this.suggestion});
  final Workspace workspace;
  final SentinelSuggestion suggestion;

  @override
  Widget build(BuildContext context) {
    final s = suggestion;
    return Padding(
      key: ValueKey('suggestion-${s.id}'),
      padding: const EdgeInsets.only(bottom: Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Quiet(context.t(SentinelFindings.suggestionKinds[s.kind] ?? SentinelCommon.none)),
          Text(inLang(context, s.titleEn, s.titleFr)),
          SyncLine(
            pending: s.pendingSync,
            error: s.syncError,
            useServerKey: ValueKey('use-server-suggestion-${s.id}'),
            tryDeviceKey: ValueKey('try-device-suggestion-${s.id}'),
            onUseServer: () async {
              await attempt(
                context,
                workspace,
                () => workspace.core.useServerRow('suggestion', s.id),
              );
            },
            onTryDevice: () async {
              await attempt(
                context,
                workspace,
                () => workspace.core.keepLocalRow('suggestion', s.id),
              );
            },
          ),
          Wrap(
            spacing: Space.sm,
            children: [
              FilledButton.tonal(
                key: ValueKey('accept-${s.id}'),
                onPressed: () async {
                  final ok = await attempt(
                    context,
                    workspace,
                    () => workspace.core.acceptSuggestion(s.id),
                  );
                  if (ok && context.mounted) say(context, SentinelFindings.accepted);
                },
                child: Text(context.t(SentinelFindings.accept)),
              ),
              TextButton(
                key: ValueKey('dismiss-${s.id}'),
                onPressed: () =>
                    attempt(context, workspace, () => workspace.core.dismissSuggestion(s.id)),
                child: Text(context.t(SentinelFindings.dismiss)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
