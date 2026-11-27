// The Desk (SURFACES.md): the morning console. Counts that matter, what is
// coming up, the latest coverage, all from stored rows (the core's
// `press_desk_counts` and calendar). Before the first records, it says what
// is missing; it never shows a made-up number.

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/press.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'assistant.dart';
import 'core_port.dart';
import 'settings.dart';
import 'paige.dart';
import 'review.dart';
import 'ui.dart';
import 'workspace.dart';

class DeskScreen extends StatefulWidget {
  const DeskScreen({super.key, required this.workspace, required this.prefs, this.today});
  final Workspace workspace;
  final Prefs prefs;

  /// Today, for a test; the device's day otherwise.
  final DateTime? today;

  @override
  State<DeskScreen> createState() => _DeskScreenState();
}

class _DeskScreenState extends State<DeskScreen> {
  PressDeskCounts? _counts;

  /// This month so far, from the core's report.
  PressReport? _month;
  List<PressCalendarItem> _coming = const [];
  String _lang = 'en';

  DateTime get _today => widget.today ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    widget.workspace.addListener(_read);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final lang = context.isFrench ? 'fr' : 'en';
    if (lang != _lang || _counts == null) {
      _lang = lang;
      _read();
    }
  }

  @override
  void dispose() {
    widget.workspace.removeListener(_read);
    super.dispose();
  }

  Future<void> _read() async {
    final core = widget.workspace.core;
    final today = dayOf(_today);
    final counts = await core.deskCounts(today);
    final month = await core.report(today.substring(0, 7), today);
    final coming = await core.calendar(today, dayOf(_today.add(const Duration(days: 14))), _lang);
    if (mounted) {
      setState(() {
        _counts = counts;
        _month = month;
        _coming = coming;
      });
    }
  }

  /// What Paige would say she noticed: arithmetic over the desk, no model
  /// (the specs' `pressStats`). The newest coverage reading negative, a
  /// campaign ending within the week, an AI answer citing the organization,
  /// feeds never read; the first that holds.
  String? _noticed(BuildContext context) {
    final w = widget.workspace;
    final fr = context.isFrench;
    final latest = w.mentions.firstOrNull;
    if (latest != null && latest.sentiment == 'negative') {
      return context.tf(PressHelp.noticedNegative, {'title': latest.title});
    }
    final today = dayOf(_today);
    final weekOut = dayOf(_today.add(const Duration(days: 7)));
    for (final c in w.campaigns) {
      final end = c.endsOn;
      if (c.status == 'active' &&
          end != null &&
          end.compareTo(today) >= 0 &&
          end.compareTo(weekOut) <= 0) {
        return context.tf(PressHelp.noticedEnding, {
          'name': c.name,
          'when': formatDay(end, french: fr),
        });
      }
    }
    final cited = w.geoPrompts.where((p) => p.result == 'cited').firstOrNull;
    if (cited != null) return context.tf(PressHelp.noticedCited, {'prompt': cited.prompt});
    final unread = w.feeds.where((f) => f.lastSyncedAt == null).length;
    if (unread > 0) return context.tf(PressHelp.noticedFeeds, {'n': '$unread'});
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final c = _counts;
    final access = AccessScope.of(context);
    final fr = context.isFrench;
    final empty =
        w.campaigns.isEmpty &&
        w.content.isEmpty &&
        w.releases.isEmpty &&
        w.contacts.isEmpty &&
        w.mentions.isEmpty;
    Widget count(String key, Msg label, int? n) => Expanded(
      child: Semantics(
        container: true,
        child: Column(
          key: ValueKey(key),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${n ?? 0}',
              style: Theme.of(context).textTheme.headlineMedium
                  ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
            Quiet(context.t(label)),
          ],
        ),
      ),
    );
    return PressPage(
      title: w.active?.name ?? context.t(PressCommon.desk),
      actions: [
        PaigeButton(workspace: w),
        IconButton(
          key: const ValueKey('open-settings'),
          tooltip: context.t(PressCommon.settings),
          icon: const Icon(LucideIcons.settings),
          onPressed: () => open(context, SettingsScreen(workspace: w, prefs: widget.prefs)),
        ),
      ],
      children: [
        Quiet(context.t(PressDesk.title)),
        if (_noticed(context) case final n? when !access.focusMode) ...[
          const SizedBox(height: Space.sm),
          Row(
            key: const ValueKey('noticed'),
            children: [
              Icon(LucideIcons.sparkles, size: 16, color: DutivaTokens.of(context).text2),
              const SizedBox(width: Space.xs),
              Expanded(child: Quiet(n)),
            ],
          ),
        ],
        const SizedBox(height: Space.md),
        if (w.notice != null) ...[Quiet(context.t(w.notice!)), const SizedBox(height: Space.sm)],
        if (empty)
          PressCard(
            children: [Text(context.t(PressDesk.emptyDesk), key: const ValueKey('empty-desk'))],
          ),
        // Paige on the device (ADR-0034): asked once the desk has something
        // in it (not in focus), then what she prepared.
        if (!empty && !access.focusMode && w.agent?.chosen == false)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.md),
            child: AgentQuestion(host: w, look: paigeLook(w)),
          ),
        if (w.proposals.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.md),
            child: AgentSuggestions(host: w, look: paigeLook(w)),
          ),
        ReviewCard(workspace: w),
        // An empty desk says so above; a card of zeros would add nothing.
        if (!empty && !access.hideCounts && !access.focusMode)
          PressCard(
            children: [
              Row(
                children: [
                  count('count-active', PressDesk.activeCampaigns, c?.activeCampaigns),
                  count('count-scheduled', PressDesk.scheduledWeek, c?.scheduledThisWeek),
                ],
              ),
              const SizedBox(height: Space.md),
              Row(
                children: [
                  count('count-coverage', PressDesk.coverage30, c?.coverageLast30Days),
                  count('count-pitches', PressDesk.pitchesWaiting, c?.pitchesWaiting),
                ],
              ),
              const SizedBox(height: Space.md),
              Row(
                children: [
                  count('count-cited', PressDesk.promptsCited, c?.promptsCited),
                  const Spacer(),
                ],
              ),
              const SizedBox(height: Space.md),
              Quiet(context.t(PressHelp.monthSoFar)),
              const SizedBox(height: Space.xs),
              Row(
                children: [
                  count('count-month-coverage', PressReportText.coverage, _month?.coverage),
                  count('count-month-content', PressReportText.content, _month?.contentPublished),
                ],
              ),
            ],
          ),
        PressCard(
          title: context.t(PressDesk.comingUp),
          children: [
            if (_coming.isEmpty) Quiet(context.t(PressDesk.nothingComing)),
            for (final i in _coming)
              ListTile(
                key: ValueKey('coming-${i.kind}-${i.id}'),
                contentPadding: EdgeInsets.zero,
                title: Text(i.title),
                subtitle: Text(
                  '${formatDay(i.start, french: fr)} · '
                  '${context.t(PressCalendar.kinds[i.kind] ?? PressCalendar.kinds['content']!)}',
                ),
              ),
          ],
        ),
        if (!access.focusMode)
          PressCard(
            title: context.t(PressDesk.latestCoverage),
            children: [
              if (w.mentions.isEmpty) Quiet(context.t(PressDesk.noCoverage)),
              for (final m in w.mentions.take(3))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(m.title),
                  subtitle: Text(
                    [
                      if (m.source.isNotEmpty) m.source,
                      if (m.publishedAt != null) formatDay(m.publishedAt!, french: fr),
                    ].join(' · '),
                  ),
                ),
            ],
          ),
        if (!access.focusMode) SweepCard(workspace: w),
        Quiet(context.t(PressCommon.recordsNote)),
      ],
    );
  }
}
