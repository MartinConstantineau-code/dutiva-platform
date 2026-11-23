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
    final coming = await core.calendar(today, dayOf(_today.add(const Duration(days: 14))), _lang);
    if (mounted) {
      setState(() {
        _counts = counts;
        _coming = coming;
      });
    }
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
        const SizedBox(height: Space.md),
        if (w.notice != null) ...[Quiet(context.t(w.notice!)), const SizedBox(height: Space.sm)],
        if (empty)
          PressCard(
            children: [Text(context.t(PressDesk.emptyDesk), key: const ValueKey('empty-desk'))],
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
