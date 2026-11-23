// Signal (SURFACES.md): coverage the desk logs, newest first. The tone is
// the person's call; the sweep that finds coverage joins later (ADR-0022).

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/press.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'report.dart';
import 'studio.dart' show CampaignChoice;
import 'paige.dart';
import 'ui.dart';
import 'watch.dart';
import 'workspace.dart';

class SignalScreen extends StatelessWidget {
  const SignalScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) {
    final w = workspace;
    final fr = context.isFrench;
    return ListenableBuilder(
      listenable: w,
      builder: (context, _) => PressPage(
        title: context.t(PressCommon.signal),
        actions: [PaigeButton(workspace: w)],
        children: [
          PressCard(
            title: context.t(PressSignal.coverage),
            trailing: IconButton(
              key: const ValueKey('new-mention'),
              tooltip: context.t(PressSignal.newMention),
              icon: const Icon(LucideIcons.plus),
              onPressed: () => open(context, MentionForm(workspace: w)),
            ),
            children: [
              if (w.mentions.isEmpty) Quiet(context.t(PressSignal.noCoverage)),
              for (final m in w.mentions)
                RecordTile(
                  key: ValueKey('mention-${m.id}'),
                  title: m.title,
                  subtitle: [
                    if (m.source.isNotEmpty) m.source,
                    if (m.publishedAt != null) formatDay(m.publishedAt!, french: fr),
                    if (PressSignal.tones[m.sentiment] case final t?) context.t(t),
                  ].join(' · '),
                  pending: m.pendingSync,
                  error: m.syncError,
                  onTap: () => open(context, MentionForm(workspace: w, mention: m)),
                ),
            ],
          ),
          SearchCard(workspace: w),
          AnswersCard(workspace: w),
          FeedsCard(workspace: w),
          OutlinedButton(
            key: const ValueKey('open-report'),
            onPressed: () => open(context, ReportScreen(workspace: w)),
            child: Text(context.t(PressReportText.open)),
          ),
        ],
      ),
    );
  }
}

class MentionForm extends StatefulWidget {
  const MentionForm({super.key, required this.workspace, this.mention});
  final Workspace workspace;
  final PressMention? mention;

  @override
  State<MentionForm> createState() => _MentionFormState();
}

class _MentionFormState extends State<MentionForm> {
  late final m = widget.mention;
  late final _title = TextEditingController(text: m?.title);
  late final _source = TextEditingController(text: m?.source);
  late final _url = TextEditingController(text: m?.url);
  late final _published = TextEditingController(text: m?.publishedAt);
  late String _tone = m?.sentiment.isNotEmpty == true ? m!.sentiment : 'neutral';
  late String? _outlet = m?.outletId;
  late String? _campaign = m?.campaignId;
  Msg? _error;

  @override
  void dispose() {
    for (final t in [_title, _source, _url, _published]) {
      t.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final navigator = Navigator.of(context);
    try {
      await widget.workspace.core.saveMention(
        PressMention(
          id: m?.id ?? '',
          outletId: _outlet,
          campaignId: _campaign,
          source: _source.text,
          title: _title.text,
          url: _url.text,
          sentiment: _tone,
          sentimentAuto: m?.sentimentAuto,
          publishedAt: orNull(_published),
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
  Widget build(BuildContext context) {
    final w = widget.workspace;
    final outlets = {for (final o in w.outlets) o.id: Msg(o.name, o.name)};
    return PressScreen(
      title: m?.title ?? context.t(PressSignal.newMention),
      actions: [
        if (m case final x?) DeleteAction(workspace: widget.workspace, kind: 'mention', id: x.id),
      ],
      children: [
        Field('mention-title', PressSignal.headline, _title),
        Field('mention-source', PressSignal.source, _source),
        Field('mention-url', PressSignal.url, _url, type: TextInputType.url),
        DateField('mention-published', PressSignal.publishedOn, _published),
        Choice(
          'mention-tone',
          PressSignal.tone,
          _tone,
          PressSignal.tones,
          (v) => setState(() => _tone = v ?? 'neutral'),
        ),
        Choice(
          'mention-outlet',
          PressMedia.outlet,
          outlets.containsKey(_outlet) ? _outlet : null,
          outlets,
          (v) => setState(() => _outlet = v),
          empty: PressCommon.none,
        ),
        CampaignChoice(
          workspace: w,
          keyName: 'mention-campaign',
          value: _campaign,
          onChanged: (v) => setState(() => _campaign = v),
        ),
        if (_error != null) FormError(context.t(_error!)),
        const SizedBox(height: Space.md),
        FilledButton(
          key: const ValueKey('mention-save'),
          onPressed: _save,
          child: Text(context.t(PressCommon.save)),
        ),
      ],
    );
  }
}
