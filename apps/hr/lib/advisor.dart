// The Advisor (ADR-0021): its conversations, a conversation, and the
// statutory estimates. The core decides everything: where the Advisor
// thinks, the crisis rule before any model (a crisis turn shows HR's fixed
// reply and the 988 card, and goes nowhere), what a device model sees. On
// `device` the app only runs the model between the core's turn and the
// core's filing of the reply.

import 'package:dutiva_design/hr.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import 'actions.dart';
import 'adaptive.dart';
import 'advisor_settings.dart';
import 'core_port.dart';
import 'device_model.dart';
import 'estimates.dart';
import 'screens.dart';
import 'sign_in.dart' show FormError;

/// The words for a failed send, by the core's code.
Msg advisorFailure(Failure f) => switch (f) {
  Failure(kind: FailureKind.offline) => HrAdvisor.errOffline,
  Failure(kind: FailureKind.rejected, code: 'rate_limited') => HrAdvisor.errLimit,
  Failure(kind: FailureKind.rejected, code: 'message_too_long') => HrAdvisor.errTooLong,
  Failure(
    kind: FailureKind.rejected,
    code: 'own_model_unreachable' || 'needs_key' || 'own_model_missing' || 'no_own_model',
  ) =>
    HrAdvisor.errOwn,
  _ => HrAdvisor.errGeneric,
};

/// One exchange in a conversation as the screen holds it.
class Exchange {
  Exchange(this.words, {this.reply, this.crisis = false, this.others = false});
  final String words;
  HrAdvisorReply? reply;
  bool crisis;
  bool others;
}

/// Sends one message where the Advisor thinks. Returns the core's reply,
/// or throws its [Failure]; a device with no model throws
/// `rejected`/`no_device_model`.
Future<HrAdvisorReply> askAdvisor(
  CorePort core,
  DeviceModels models, {
  required String? threadId,
  required String text,
  required String lang,
}) async {
  final brain = await core.advisorBrain();
  if (brain != 'device') return core.advisorSend(threadId, text, lang);
  final turn = await core.advisorLocalTurn(threadId, text, lang);
  if (turn.kind == 'crisis') {
    return HrAdvisorReply(
      kind: 'crisis',
      reply: turn.crisisReply ?? '',
      others: turn.others,
      legalBasis: const [],
      notes: const [],
      professionalReview: false,
      actions: const [],
    );
  }
  final engine = await models.ready();
  if (engine == null) throw const Failure(kind: FailureKind.rejected, code: 'no_device_model');
  final answer = await engine.answer(turn.lines, lang: lang);
  return core.advisorLocalAnswer(threadId, text, answer);
}

/// The Advisor's tab: ask, the conversations, the estimates.
class AdvisorScreen extends StatefulWidget {
  const AdvisorScreen({super.key, required this.core, required this.models});
  final CorePort core;
  final DeviceModels models;

  @override
  State<AdvisorScreen> createState() => _AdvisorScreenState();
}

class _AdvisorScreenState extends State<AdvisorScreen> {
  List<HrAdvisorThread> _threads = const [];

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    try {
      final t = await widget.core.advisorThreads();
      if (mounted) setState(() => _threads = t);
    } on Failure {
      // The list stays as it was.
    }
  }

  Future<void> _open(String? threadId) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            ConversationScreen(core: widget.core, models: widget.models, threadId: threadId),
      ),
    );
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    return HrPage(
      title: context.t(HrCommon.advisorTitle),
      children: [
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                key: const ValueKey('new-conversation'),
                onPressed: () => _open(null),
                icon: const Icon(LucideIcons.messageCirclePlus),
                label: Text(context.t(HrAdvisor.newConversation)),
              ),
            ),
            const SizedBox(width: Space.sm),
            IconButton(
              key: const ValueKey('advisor-settings'),
              tooltip: context.t(HrAdvisor.thinksTitle),
              icon: const Icon(LucideIcons.cpu),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => AdvisorSettings(core: widget.core, models: widget.models),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: Space.md),
        HrCard(
          title: context.t(HrAdvisor.conversations),
          children: [
            if (_threads.isEmpty) Quiet(context.t(HrAdvisor.noConversations)),
            for (final th in _threads)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(th.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: th.local
                    ? Text(context.t(HrAdvisor.onDevice), style: TextStyle(color: t.text3))
                    : null,
                trailing: Icon(LucideIcons.chevronRight, color: t.text3),
                onTap: () => _open(th.id),
              ),
          ],
        ),
        ListTile(
          key: const ValueKey('open-estimates'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(LucideIcons.calculator),
          title: Text(context.t(HrAdvisor.estimates)),
          trailing: Icon(LucideIcons.chevronRight, color: t.text3),
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute<void>(builder: (_) => EstimatesScreen(core: widget.core))),
        ),
        const SizedBox(height: Space.md),
        Quiet(context.t(HrCommon.disclaimer)),
      ],
    );
  }
}

/// The statutory estimates, on their own page.
class EstimatesScreen extends StatelessWidget {
  const EstimatesScreen({super.key, required this.core});
  final CorePort core;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.t(HrAdvisor.estimates))),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.all(Space.lg),
            children: [
              Quiet(context.t(HrCommon.advisorIntro)),
              const SizedBox(height: Space.md),
              TerminationCard(core: core),
              OvertimeCard(core: core),
              Quiet(context.t(HrCommon.disclaimer)),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The fixed reply and the 988 card: a crisis turn, on every model.
class CrisisCard extends StatelessWidget {
  const CrisisCard({super.key, required this.reply, required this.others});
  final String reply;
  final bool others;

  @override
  Widget build(BuildContext context) => HrCard(
    key: const ValueKey('crisis-card'),
    care: true,
    title: context.t(HrAdvisor.crisisTitle),
    children: [
      Semantics(liveRegion: true, child: Text(reply)),
      const SizedBox(height: Space.md),
      Wrap(
        spacing: Space.sm,
        runSpacing: Space.sm,
        children: [
          if (others)
            FilledButton.icon(
              onPressed: () => launchUrl(Uri(scheme: 'tel', path: '911')),
              icon: const Icon(LucideIcons.phone),
              label: Text(context.t(HrAdvisor.call911)),
            ),
          FilledButton.icon(
            key: const ValueKey('crisis-988'),
            onPressed: () => launchUrl(Uri(scheme: 'tel', path: '988')),
            icon: const Icon(LucideIcons.phone),
            label: Text(context.t(HrCommon.crisisCall)),
          ),
        ],
      ),
    ],
  );
}

class ConversationScreen extends StatefulWidget {
  const ConversationScreen({super.key, required this.core, required this.models, this.threadId});
  final CorePort core;
  final DeviceModels models;
  final String? threadId;

  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen> {
  final _input = TextEditingController();
  late String? _thread = widget.threadId;
  List<HrAdvisorMessage> _earlier = const [];
  final _exchanges = <Exchange>[];
  bool _busy = false;
  Msg? _error;

  @override
  void initState() {
    super.initState();
    if (_thread != null) _load();
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final m = await widget.core.advisorMessages(_thread!);
      if (mounted) setState(() => _earlier = m);
    } on Failure {
      // Shown empty; a send still works.
    }
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _busy) return;
    final lang = context.isFrench ? 'fr' : 'en';
    final x = Exchange(text);
    setState(() {
      _busy = true;
      _error = null;
      _exchanges.add(x);
    });
    try {
      final r = await askAdvisor(
        widget.core,
        widget.models,
        threadId: _thread,
        text: text,
        lang: lang,
      );
      Feel.commit();
      setState(() {
        x
          ..reply = r
          ..crisis = r.kind == 'crisis'
          ..others = r.others;
        if (r.threadId != null) _thread = r.threadId;
        _input.clear();
      });
    } on Failure catch (f) {
      setState(() {
        _exchanges.remove(x);
        _error = f.code == 'no_device_model' ? HrAdvisor.errNoDeviceModel : advisorFailure(f);
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _forget() async {
    final id = _thread;
    if (id == null) return;
    await widget.core.forgetAdvisorThread(id);
    if (mounted) Navigator.of(context).pop();
  }

  Widget _bubble(BuildContext context, String role, String text) {
    final t = DutivaTokens.of(context);
    final mine = role == 'user';
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: Space.sm),
        padding: const EdgeInsets.all(Space.md),
        constraints: const BoxConstraints(maxWidth: 560),
        decoration: BoxDecoration(
          color: mine ? t.raised : t.panel,
          borderRadius: BorderRadius.circular(Radii.panel),
          border: Border.all(color: t.line),
        ),
        child: SelectableText(text),
      ),
    );
  }

  Widget _reply(BuildContext context, HrAdvisorReply r) {
    final t = DutivaTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _bubble(context, 'assistant', r.reply),
        if (r.jurisdiction != null)
          Quiet('${context.t(HrAdvisor.jurisdiction)}: ${r.jurisdiction}'),
        if (r.legalBasis.isNotEmpty)
          Quiet('${context.t(HrAdvisor.legalBasis)}: ${r.legalBasis.join('; ')}'),
        for (final n in r.notes) Text(n, style: TextStyle(color: t.warn)),
        if (r.professionalReview)
          Text(context.t(HrAdvisor.review), style: TextStyle(color: t.warn)),
        const SizedBox(height: Space.sm),
        for (final a in r.actions) ActionCard(core: widget.core, action: a),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final local = _thread?.startsWith('local-') ?? false;
    return Scaffold(
      appBar: AppBar(
        title: Text(context.t(HrAdvisor.ask)),
        actions: [
          if (local)
            IconButton(
              tooltip: context.t(HrAdvisor.forget),
              icon: const Icon(LucideIcons.trash2),
              onPressed: _forget,
            ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.all(Space.lg),
                    children: [
                      for (final m in _earlier) _bubble(context, m.role, m.content),
                      for (final x in _exchanges) ...[
                        _bubble(context, 'user', x.words),
                        if (x.crisis)
                          CrisisCard(reply: x.reply?.reply ?? '', others: x.others)
                        else if (x.reply case final r?)
                          _reply(context, r),
                      ],
                      if (_busy) Quiet(context.t(HrAdvisor.thinking)),
                      if (_error != null) FormError(context.t(_error!)),
                      const SizedBox(height: Space.md),
                      Quiet(context.t(HrCommon.disclaimer)),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, Space.md),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: TextField(
                          key: const ValueKey('advisor-input'),
                          controller: _input,
                          minLines: 1,
                          maxLines: 6,
                          textInputAction: TextInputAction.newline,
                          decoration: InputDecoration(
                            labelText: context.t(HrAdvisor.ask),
                            helperText: context.t(HrAdvisor.askHint),
                          ),
                        ),
                      ),
                      const SizedBox(width: Space.sm),
                      IconButton.filled(
                        key: const ValueKey('advisor-send'),
                        tooltip: context.t(HrAdvisor.send),
                        onPressed: _busy ? null : _send,
                        icon: const Icon(LucideIcons.send),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
