// Plan (SURFACES.md): campaigns, and the editorial calendar a month at a
// time. The calendar is the core's synthesis of stored dates; dates change
// in their own records, never here.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/press.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'media.dart' show PitchForm;
import 'studio.dart' show ContentForm, ReleaseForm;
import 'paige.dart';
import 'ui.dart';
import 'workspace.dart';

class PlanScreen extends StatefulWidget {
  const PlanScreen({super.key, required this.workspace, this.today});
  final Workspace workspace;

  /// Today, for a test.
  final DateTime? today;

  @override
  State<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends State<PlanScreen> {
  late final DateTime _today = widget.today ?? DateTime.now();
  late DateTime _month = DateTime(_today.year, _today.month);
  List<PressCalendarItem> _items = const [];
  String _lang = 'en';

  @override
  void initState() {
    super.initState();
    widget.workspace.addListener(_read);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _lang = context.isFrench ? 'fr' : 'en';
    _read();
  }

  @override
  void dispose() {
    widget.workspace.removeListener(_read);
    super.dispose();
  }

  Future<void> _read() async {
    final last = DateTime(_month.year, _month.month + 1, 0);
    final items = await widget.workspace.core.calendar(dayOf(_month), dayOf(last), _lang);
    if (mounted) setState(() => _items = items);
  }

  /// The record a calendar item stands for; dates change there, not here.
  Widget? _recordOf(PressCalendarItem i) {
    final w = widget.workspace;
    return switch (i.kind) {
      'campaign' =>
        w.campaigns
            .where((x) => x.id == i.id)
            .map<Widget>((x) => CampaignForm(workspace: w, campaign: x))
            .firstOrNull,
      'content' =>
        w.content
            .where((x) => x.id == i.id)
            .map<Widget>((x) => ContentForm(workspace: w, content: x))
            .firstOrNull,
      'release' =>
        w.releases
            .where((x) => x.id == i.id)
            .map<Widget>((x) => ReleaseForm(workspace: w, release: x))
            .firstOrNull,
      'pitch' =>
        w.pitches
            .where((x) => x.id == i.id)
            .map<Widget>((x) => PitchForm(workspace: w, pitch: x))
            .firstOrNull,
      _ => null,
    };
  }

  void _move(int months) {
    Feel.selection();
    setState(() => _month = DateTime(_month.year, _month.month + months));
    _read();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final fr = context.isFrench;
    return ListenableBuilder(
      listenable: w,
      builder: (context, _) => PressPage(
        title: context.t(PressCommon.plan),
        actions: [PaigeButton(workspace: w)],
        children: [
          PressCard(
            title: context.t(PressCampaigns.title),
            trailing: IconButton(
              key: const ValueKey('new-campaign'),
              tooltip: context.t(PressCampaigns.newOne),
              icon: const Icon(LucideIcons.plus),
              onPressed: () => open(context, CampaignForm(workspace: w)),
            ),
            children: [
              if (w.campaigns.isEmpty) Quiet(context.t(PressCampaigns.empty)),
              for (final c in w.campaigns)
                RecordTile(
                  key: ValueKey('campaign-${c.id}'),
                  title: c.name,
                  subtitle: [
                    context.t(
                      PressCampaigns.statuses[c.status] ?? PressCampaigns.statuses['draft']!,
                    ),
                    if (c.startsOn != null) formatDay(c.startsOn!, french: fr),
                  ].join(' · '),
                  pending: c.pendingSync,
                  error: c.syncError,
                  workspace: w,
                  kind: 'campaign',
                  id: c.id,
                  onTap: () => open(context, CampaignForm(workspace: w, campaign: c)),
                ),
            ],
          ),
          PressCard(
            title: context.t(PressCalendar.title),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      formatMonth(dayOf(_month), french: fr),
                      key: const ValueKey('calendar-month'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('calendar-previous'),
                    tooltip: context.t(PressCalendar.previous),
                    icon: const Icon(LucideIcons.chevronLeft),
                    onPressed: () => _move(-1),
                  ),
                  IconButton(
                    key: const ValueKey('calendar-next'),
                    tooltip: context.t(PressCalendar.next),
                    icon: const Icon(LucideIcons.chevronRight),
                    onPressed: () => _move(1),
                  ),
                ],
              ),
              Quiet(context.t(PressCalendar.note)),
              const SizedBox(height: Space.sm),
              if (_items.isEmpty) Quiet(context.t(PressCalendar.none)),
              for (final i in _items)
                ListTile(
                  key: ValueKey('calendar-${i.kind}-${i.id}'),
                  contentPadding: EdgeInsets.zero,
                  onTap: _recordOf(i) == null ? null : () => open(context, _recordOf(i)!),
                  trailing: Icon(Icons.chevron_right, color: DutivaTokens.of(context).text3),
                  title: Text(i.title),
                  subtitle: Text(
                    '${[formatDay(i.start, french: fr), if (i.end != null && i.end != i.start) formatDay(i.end!, french: fr)].join(' – ')} · '
                    '${context.t(PressCalendar.kinds[i.kind] ?? PressCalendar.kinds['content']!)}',
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class CampaignForm extends StatefulWidget {
  const CampaignForm({super.key, required this.workspace, this.campaign});
  final Workspace workspace;
  final PressCampaign? campaign;

  @override
  State<CampaignForm> createState() => _CampaignFormState();
}

class _CampaignFormState extends State<CampaignForm> {
  late final c = widget.campaign;
  late final _name = TextEditingController(text: c?.name);
  late final _objective = TextEditingController(text: c?.objective);
  late final _budget = TextEditingController(text: c?.budgetCad);
  late final _starts = TextEditingController(text: c?.startsOn);
  late final _ends = TextEditingController(text: c?.endsOn);
  late String _channel = c?.channel.isNotEmpty == true ? c!.channel : 'mixed';
  late String _status = c?.status.isNotEmpty == true ? c!.status : 'draft';
  Msg? _error;

  @override
  void dispose() {
    for (final t in [_name, _objective, _budget, _starts, _ends]) {
      t.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final navigator = Navigator.of(context);
    try {
      await widget.workspace.core.saveCampaign(
        PressCampaign(
          id: c?.id ?? '',
          name: _name.text,
          channel: _channel,
          status: _status,
          objective: _objective.text,
          budgetCad: orNull(_budget),
          startsOn: orNull(_starts),
          endsOn: orNull(_ends),
          createdAt: c?.createdAt,
          pendingSync: false,
        ),
      );
      Feel.commit();
      await widget.workspace.changed();
      navigator.pop();
    } on Failure catch (f) {
      setState(() => _error = failureWords(f));
    }
  }

  @override
  Widget build(BuildContext context) => PressScreen(
    title: c?.name ?? context.t(PressCampaigns.newOne),
    actions: [
      if (c case final x?) DeleteAction(workspace: widget.workspace, kind: 'campaign', id: x.id),
    ],
    children: [
      Field('campaign-name', PressCampaigns.name, _name),
      Choice(
        'campaign-channel',
        PressCampaigns.channel,
        _channel,
        PressCampaigns.channels,
        (v) => setState(() => _channel = v ?? 'mixed'),
      ),
      Choice(
        'campaign-status',
        PressCampaigns.status,
        _status,
        PressCampaigns.statuses,
        (v) => setState(() => _status = v ?? 'draft'),
      ),
      Field('campaign-objective', PressCampaigns.objective, _objective, lines: 3),
      Field(
        'campaign-budget',
        PressCampaigns.budget,
        _budget,
        type: const TextInputType.numberWithOptions(decimal: true),
      ),
      DateField('campaign-starts', PressCampaigns.starts, _starts),
      DateField('campaign-ends', PressCampaigns.ends, _ends),
      if (_error != null) FormError(context.t(_error!)),
      const SizedBox(height: Space.md),
      FilledButton(
        key: const ValueKey('campaign-save'),
        onPressed: _save,
        child: Text(context.t(PressCommon.save)),
      ),
    ],
  );
}
