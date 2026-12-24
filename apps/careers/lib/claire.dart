// Claire (ADR-0026, decision 8; ADR-0018): her conversations and a
// conversation. The core builds every turn and files every reply; the app
// only runs a turn on this device's model when Claire thinks here. A crisis
// message reaches no model anywhere: the core gives the fixed reply, and the
// card offers 988 (and 911 when someone else is in danger). A conversation
// opens at its newest message, follows a new reply to its start, keeps an
// answer to a readable width, copies it, asks for the rest of one that
// stopped too soon, and on a computer Enter sends (the Advisor audit,
// 2026-11-30, for every assistant).

import 'package:dutiva_assistant/dutiva_assistant.dart'
    show AnswerWidth, ConversationFollow, ReplyTools, SendOnEnter;
import 'package:dutiva_design/copy_text.dart';
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/markdown.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/careers.dart';
import 'package:dutiva_device_ai/dutiva_device_ai.dart' show DeviceSetupGate;
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'brand.dart';
import 'claire_settings.dart';
import 'core_port.dart';
import 'device_model.dart';
import 'ui.dart';
import 'workspace.dart';

/// Sends one message where Claire thinks. Returns the core's reply, or
/// throws its [Failure]; a device with no model throws
/// `rejected`/`no_device_model`.
Future<CareersClaireReply> askClaire(
  CorePort core,
  DeviceModels models, {
  required String? threadId,
  required String text,
  required String lang,
}) async {
  final brain = await core.claireBrain();
  if (brain != 'device') return core.claireSend(threadId, text, lang);
  final turn = await core.claireLocalTurn(threadId, text, lang);
  if (turn.kind == 'crisis') {
    return CareersClaireReply(
      kind: 'crisis',
      reply: turn.crisisReply ?? '',
      others: turn.others,
      suggests: const [],
      sources: const [],
    );
  }
  final engine = await models.ready();
  if (engine == null) throw const Failure(kind: FailureKind.rejected, code: 'no_device_model');
  final answer = await engine.answer(turn.lines, lang: lang);
  return core.claireLocalAnswer(threadId, text, answer);
}

/// What went wrong with Claire, in words.
Msg claireTrouble(Failure f) => switch ((f.kind, f.code)) {
  (FailureKind.offline, _) => CareersClaire.errOffline,
  (_, 'no_device_model' || 'use_device') => CareersClaire.errNoDeviceModel,
  (_, 'message_too_long') => CareersClaire.errTooLong,
  (_, 'daily_limit' || 'rate_limited') => CareersClaire.errLimit,
  (_, 'own_model_unreachable' || 'needs_key' || 'own_model_missing') => CareersClaire.errOwn,
  _ => CareersClaire.errGeneric,
};

/// Claire's conversations.
class ClaireScreen extends StatefulWidget {
  const ClaireScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<ClaireScreen> createState() => _ClaireScreenState();
}

class _ClaireScreenState extends State<ClaireScreen> {
  List<CareersClaireThread> _threads = const [];

  @override
  void initState() {
    super.initState();
    _load(refresh: true);
  }

  Future<void> _load({bool refresh = false}) async {
    final core = widget.workspace.core;
    if (refresh) {
      try {
        await core.claireRefresh();
      } on Failure {
        // Offline: what is on this device still reads.
      }
    }
    final t = await core.claireThreads();
    if (mounted) setState(() => _threads = t);
  }

  Future<void> _open(String? threadId) async {
    await open(context, ConversationScreen(workspace: widget.workspace, threadId: threadId));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final fr = context.isFrench;
    return CareersPage(
      title: context.t(CareersClaire.name),
      actions: [
        IconButton(
          key: const ValueKey('claire-settings'),
          tooltip: context.t(CareersClaire.thinksTitle),
          icon: const Icon(LucideIcons.cpu),
          onPressed: () => open(
            context,
            ClaireSettings(core: widget.workspace.core, models: widget.workspace.models),
          ),
        ),
      ],
      children: [
        WarmPanel(
          children: [
            Text(context.t(CareersClaire.intro)),
            const SizedBox(height: Space.sm),
          ],
        ),
        const SizedBox(height: Space.md),
        FilledButton.icon(
          key: const ValueKey('claire-new'),
          icon: const Icon(LucideIcons.messageSquarePlus),
          onPressed: () => _open(null),
          label: Text(context.t(CareersClaire.newConversation)),
        ),
        const SizedBox(height: Space.lg),
        CareersCard(
          title: context.t(CareersClaire.conversations),
          children: [
            if (_threads.isEmpty) Quiet(context.t(CareersClaire.noConversations)),
            for (final t in _threads)
              RecordTile(
                key: ValueKey('thread-${t.id}'),
                title: t.title.isEmpty ? context.t(CareersClaire.defaultThread) : t.title,
                subtitle: [
                  if (t.updatedAt != null && t.updatedAt!.length >= 10)
                    formatDay(t.updatedAt!.substring(0, 10), french: fr),
                  if (t.local) context.t(CareersClaire.onDevice),
                ].join(' · '),
                onTap: () => _open(t.id),
              ),
          ],
        ),
      ],
    );
  }
}

/// One conversation with Claire.
class ConversationScreen extends StatefulWidget {
  const ConversationScreen({super.key, required this.workspace, this.threadId});
  final Workspace workspace;
  final String? threadId;

  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen> {
  late String? _thread = widget.threadId;
  List<CareersClaireMessage> _messages = const [];
  List<String> _suggests = const [];
  List<CareersClaireSource> _sources = const [];
  CareersClaireReply? _crisis;
  final _text = TextEditingController();
  final _follow = ConversationFollow();
  bool _busy = false;
  Msg? _error;

  CorePort get _core => widget.workspace.core;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _text.dispose();
    _follow.dispose();
    super.dispose();
  }

  /// Reads the conversation; it opens at its newest message, and a new
  /// reply shows from its start.
  Future<void> _load({bool reply = false}) async {
    final t = _thread;
    if (t == null) return;
    final m = await _core.claireMessages(t);
    if (!mounted) return;
    setState(() => _messages = m);
    reply ? _follow.toNewest() : _follow.toEnd();
  }

  Future<void> _send([String? said]) async {
    final text = (said ?? _text.text).trim();
    if (text.isEmpty || _busy) return;
    final lang = context.isFrench ? 'fr' : 'en';
    setState(() {
      _busy = true;
      _error = null;
      _crisis = null;
    });
    _follow.toEnd();
    try {
      final r = await askClaire(
        _core,
        widget.workspace.models,
        threadId: _thread,
        text: text,
        lang: lang,
      );
      _text.clear();
      if (r.kind == 'crisis') {
        setState(() => _crisis = r);
      } else {
        Feel.commit();
        _thread = r.threadId ?? _thread;
        _suggests = r.suggests;
        _sources = r.sources;
        await _load(reply: true);
      }
    } on Failure catch (f) {
      setState(() => _error = claireTrouble(f));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _forget() async {
    final t = _thread;
    if (t == null) return;
    final navigator = Navigator.of(context);
    await _core.forgetClaireThread(t);
    navigator.pop();
  }

  Widget _source(BuildContext context, int index, CareersClaireSource source) {
    final raw = source.url;
    final uri = raw == null ? null : safeHttpsUri(raw);
    if (uri == null) return Quiet(source.label);
    return TextButton(
      key: ValueKey('source-$index'),
      onPressed: () => launchUrl(uri),
      child: Text(source.label),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tk = DutivaTokens.of(context);
    final local = _thread?.startsWith('local-') ?? false;
    final newest = _messages.lastIndexWhere((m) => m.role != 'user');
    return DutivaPage(
      title: context.t(CareersClaire.name),
      actions: [
        if (local)
          IconButton(
            key: const ValueKey('claire-forget'),
            tooltip: context.t(CareersClaire.forget),
            icon: const Icon(LucideIcons.trash2),
            onPressed: _forget,
          ),
      ],
      selectable: false,
      body: Column(
        children: [
          Expanded(
            child: ListView(
              controller: _follow.scroll,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.all(Space.lg),
              children: [
                DeviceSetupGate(
                  brain: widget.workspace.core.claireBrain,
                  port: widget.workspace.models,
                  assistant: const Msg('Claire', 'Claire'),
                  warmUp: warmUpOf(widget.workspace.models),
                ),
                if (_messages.isEmpty && _crisis == null) Quiet(context.t(CareersClaire.intro)),
                for (final (i, m) in _messages.indexed)
                  if (m.role == 'user')
                    _Bubble(message: m)
                  else
                    Column(
                      key: i == newest ? _follow.newest : null,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _Bubble(message: m),
                        ReplyTools(
                          text: m.content,
                          newest: i == newest,
                          enabled: !_busy,
                          onContinue: () => _send(context.t(ConversationText.keepGoingAsk)),
                        ),
                      ],
                    ),
                if (_sources.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Space.sm),
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        Quiet('${context.t(CareersClaire.sources)}:'),
                        for (final (index, source) in _sources.indexed)
                          _source(context, index, source),
                      ],
                    ),
                  ),
                if (_crisis case final c?) CrisisCard(reply: c.reply, others: c.others),
                if (_suggests.isNotEmpty && _crisis == null)
                  Wrap(
                    spacing: Space.sm,
                    runSpacing: Space.xs,
                    children: [
                      for (final s in _suggests)
                        ActionChip(label: Text(s), onPressed: _busy ? null : () => _send(s)),
                    ],
                  ),
                if (_busy) Quiet(context.t(CareersClaire.thinking)),
                if (_error != null) FormError(context.t(_error!)),
              ],
            ),
          ),
          Container(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: tk.line)),
            ),
            padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.sm, Space.sm),
            child: Row(
              children: [
                Expanded(
                  child: SendOnEnter(
                    controller: _text,
                    enabled: !_busy,
                    onSend: _send,
                    child: TextField(
                      key: const ValueKey('claire-text'),
                      controller: _text,
                      minLines: 1,
                      maxLines: 5,
                      maxLength: 1200,
                      textInputAction: TextInputAction.newline,
                      decoration: InputDecoration(
                        hintText: onComputer
                            ? '${context.t(CareersClaire.askHint)} · ${context.t(ConversationText.enterSends)}'
                            : context.t(CareersClaire.askHint),
                        counterText: '',
                      ),
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('claire-send'),
                  tooltip: context.t(CareersClaire.send),
                  icon: const Icon(LucideIcons.sendHorizontal),
                  onPressed: _busy ? null : _send,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message});
  final CareersClaireMessage message;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final mine = message.role == 'user';
    return AnswerWidth(
      mine: mine,
      child: Container(
        margin: const EdgeInsets.only(bottom: Space.sm),
        padding: const EdgeInsets.all(Space.md),
        decoration: BoxDecoration(
          color: mine ? t.raised : t.panel,
          border: Border.all(color: t.line),
          borderRadius: BorderRadius.circular(Radii.panel),
        ),
        child: mine
            ? CopyableText(message.content)
            : MarkdownText(message.content, onLink: launchUrl),
      ),
    );
  }
}

/// The fixed reply to a crisis message, with the way to call.
class CrisisCard extends StatelessWidget {
  const CrisisCard({super.key, required this.reply, required this.others});
  final String reply;
  final bool others;

  @override
  Widget build(BuildContext context) => CareersCard(
    key: const ValueKey('crisis-card'),
    title: context.t(CareersClaire.crisisTitle),
    children: [
      Semantics(liveRegion: true, child: Text(reply)),
      const SizedBox(height: Space.md),
      Wrap(
        spacing: Space.sm,
        runSpacing: Space.sm,
        children: [
          if (others)
            FilledButton(
              onPressed: () => launchUrl(Uri.parse('tel:911')),
              child: Text(context.t(CareersClaire.call911)),
            ),
          FilledButton.tonal(
            key: const ValueKey('call-988'),
            onPressed: () => launchUrl(Uri.parse('tel:988')),
            child: Text(context.t(CareersClaire.call988)),
          ),
        ],
      ),
    ],
  );
}
