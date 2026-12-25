// Paige (ADR-0022, decision 5; ADR-0018): her conversations and a
// conversation. The core builds every turn and files every reply; the app
// only runs a turn on this device's model when she thinks here. A crisis
// message reaches no model anywhere: the core gives the fixed reply, and the
// card offers 988 (and 911 when someone else is in danger).
//
// Paige opens from the button at the top of every page rather than a sixth
// tab: a phone's bottom bar holds five destinations (AGENTS.md rule 8).
//
// A conversation opens at its newest message and follows a new reply to
// its start; an answer keeps a readable width, copies, and asks for the
// rest when it stopped too soon; on a computer Enter sends (the Advisor
// audit, 2026-11-30, for every assistant).

import 'package:dutiva_assistant/dutiva_assistant.dart'
    show AnswerWidth, ConversationFollow, ReplyTools, SendOnEnter;
import 'package:dutiva_design/copy_text.dart';
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/markdown.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:file_selector/file_selector.dart';
import 'package:dutiva_device_ai/dutiva_device_ai.dart' show DeviceSetupGate;
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/press.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'device_model.dart';
import 'media.dart' show openLinkOrTell;
import 'paige_settings.dart';
import 'ui.dart';
import 'workspace.dart';

/// Sends one message where Paige thinks. Returns the core's reply, or throws
/// its [Failure]; a device with no model throws `rejected`/`no_device_model`.
Future<PressPaigeReply> askPaige(
  CorePort core,
  DeviceModels models, {
  required String? threadId,
  required String text,
  required String lang,
  List<PressAttachment> files = const [],
}) async {
  final brain = await core.paigeBrain();
  if (brain != 'device') return core.paigeSend(threadId, text, lang, files);
  final turn = await core.paigeLocalTurn(threadId, text, lang, files);
  if (turn.kind == 'crisis') {
    return PressPaigeReply(
      kind: 'crisis',
      reply: turn.crisisReply ?? '',
      others: turn.others,
      sources: const [],
      suggests: const [],
    );
  }
  final engine = await models.ready();
  if (engine == null) throw const Failure(kind: FailureKind.rejected, code: 'no_device_model');
  final answer = await engine.answer(turn.lines, lang: lang);
  return core.paigeLocalAnswer(threadId, text, answer, [for (final f in files) f.name]);
}

/// The system's file picker, for what Paige reads: images and text files.
Future<List<PressAttachment>> pickPaigeFiles() async {
  const group = XTypeGroup(
    label: 'files',
    extensions: ['png', 'jpg', 'jpeg', 'webp', 'gif', 'txt', 'md', 'csv'],
    mimeTypes: [
      'image/png',
      'image/jpeg',
      'image/webp',
      'image/gif',
      'text/plain',
      'text/markdown',
      'text/csv',
    ],
    uniformTypeIdentifiers: [
      'public.png',
      'public.jpeg',
      'org.webmproject.webp',
      'com.compuserve.gif',
      'public.plain-text',
      'net.daringfireball.markdown',
      'public.comma-separated-values-text',
    ],
  );
  final files = await openFiles(acceptedTypeGroups: const [group]);
  return [for (final f in files) PressAttachment(name: f.name, bytes: await f.readAsBytes())];
}

/// The picker the conversation uses; a test swaps it.
@visibleForTesting
Future<List<PressAttachment>> Function() paigeFilePicker = pickPaigeFiles;

/// What went wrong with Paige, in words.
Msg paigeTrouble(Failure f) => switch ((f.kind, f.code)) {
  (FailureKind.offline, _) => PressPaige.errOffline,
  (_, 'no_device_model') => PressPaige.errNoDeviceModel,
  (_, 'message_too_long') => PressPaige.errTooLong,
  (_, 'ai_usage_limit' || 'rate_limited') => PressPaige.errLimit,
  (_, 'no_route' || 'no_key' || 'usage_unavailable') => PressPaige.errNotReady,
  (_, 'own_model_unreachable' || 'needs_key' || 'own_model_missing') => PressPaige.errOwn,
  (_, 'not_undoable') => PressPaige.errUndo,
  (_, 'attach_too_many') => PressHelp.attachTooMany,
  (_, 'attach_too_large' || 'attach_too_much_text') => PressHelp.attachTooLarge,
  (_, 'attach_unsupported') => PressHelp.attachUnsupported,
  (_, 'image_dutiva_only') => PressHelp.attachImageDutiva,
  _ => PressPaige.errGeneric,
};

/// The button at the top of every page that opens Paige.
class PaigeButton extends StatelessWidget {
  const PaigeButton({super.key, required this.workspace});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) => IconButton(
    key: const ValueKey('open-paige'),
    tooltip: context.t(PressPaige.ask),
    icon: const Icon(LucideIcons.sparkles),
    onPressed: () => open(context, PaigeScreen(workspace: workspace)),
  );
}

/// Paige's conversations.
class PaigeScreen extends StatefulWidget {
  const PaigeScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<PaigeScreen> createState() => _PaigeScreenState();
}

class _PaigeScreenState extends State<PaigeScreen> {
  List<PressPaigeThread> _threads = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final t = await widget.workspace.core.paigeThreads();
    if (mounted) setState(() => _threads = t);
  }

  Future<void> _open(String? threadId) async {
    await open(context, ConversationScreen(workspace: widget.workspace, threadId: threadId));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final fr = context.isFrench;
    return PressScreen(
      title: context.t(PressPaige.name),
      actions: [
        IconButton(
          key: const ValueKey('paige-settings'),
          tooltip: context.t(PressPaige.thinksTitle),
          icon: const Icon(LucideIcons.cpu),
          onPressed: () => open(
            context,
            PaigeSettings(core: widget.workspace.core, models: widget.workspace.models),
          ),
        ),
      ],
      children: [
        Quiet(context.t(PressPaige.intro)),
        const SizedBox(height: Space.md),
        FilledButton.icon(
          key: const ValueKey('paige-new'),
          icon: const Icon(LucideIcons.messageSquarePlus),
          onPressed: () => _open(null),
          label: Text(context.t(PressPaige.newConversation)),
        ),
        const SizedBox(height: Space.lg),
        PressCard(
          title: context.t(PressPaige.conversations),
          children: [
            if (_threads.isEmpty) Quiet(context.t(PressPaige.noConversations)),
            for (final t in _threads)
              RecordTile(
                key: ValueKey('thread-${t.id}'),
                title: t.title.isEmpty ? context.t(PressPaige.defaultThread) : t.title,
                subtitle: [
                  if (t.updatedAt != null) formatDay(t.updatedAt!, french: fr),
                  if (t.local) context.t(PressPaige.onDevice),
                ].join(' · '),
                onTap: () => _open(t.id),
              ),
          ],
        ),
      ],
    );
  }
}

/// One conversation with Paige.
class ConversationScreen extends StatefulWidget {
  const ConversationScreen({super.key, required this.workspace, this.threadId});
  final Workspace workspace;
  final String? threadId;

  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen> {
  late String? _thread = widget.threadId;
  List<PressPaigeMessage> _messages = const [];
  List<String> _sources = const [];
  List<String> _suggests = const [];
  PressPaigeReply? _crisis;
  final _text = TextEditingController();
  final _follow = ConversationFollow();
  List<PressAttachment> _files = const [];
  bool _busy = false;
  Msg? _error;

  CorePort get _core => widget.workspace.core;

  Future<void> _attach() async {
    final picked = await paigeFilePicker();
    if (picked.isEmpty || !mounted) return;
    setState(() {
      _files = [..._files, ...picked];
      _error = _files.length > 4 ? PressHelp.attachTooMany : null;
    });
  }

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
    final m = await _core.paigeMessages(t);
    if (!mounted) return;
    setState(() => _messages = m);
    reply ? _follow.toNewest() : _follow.toEnd();
  }

  Future<void> _send([String? said]) async {
    final text = (said ?? _text.text).trim();
    final files = said == null ? _files : const <PressAttachment>[];
    if (text.isEmpty && files.isEmpty || _busy) return;
    final lang = context.isFrench ? 'fr' : 'en';
    setState(() {
      _busy = true;
      _error = null;
      _crisis = null;
    });
    _follow.toEnd();
    try {
      final r = await askPaige(
        _core,
        widget.workspace.models,
        threadId: _thread,
        text: text,
        lang: lang,
        files: files,
      );
      // Words sent from elsewhere (a suggestion, Continue) leave the box
      // and its files as they were.
      if (said == null) {
        _text.clear();
        _files = const [];
      }
      if (r.kind == 'crisis') {
        setState(() => _crisis = r);
      } else {
        Feel.commit();
        _thread = r.threadId ?? _thread;
        _sources = r.sources;
        _suggests = r.suggests;
        await _load(reply: true);
        // What she did on the desk shows on its own surface at once.
        if (r.action != null) await widget.workspace.changed();
      }
    } on Failure catch (f) {
      setState(() => _error = paigeTrouble(f));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _undo(PressPaigeMessage m) async {
    final t = _thread;
    final id = m.messageId;
    if (t == null || id == null) return;
    try {
      await _core.paigeUndo(t, id);
      Feel.commit();
      await _load();
      await widget.workspace.changed();
    } on Failure catch (f) {
      setState(() => _error = paigeTrouble(f));
    }
  }

  Future<void> _forget() async {
    final t = _thread;
    if (t == null) return;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final words = context.t;
    final yes = await showAdaptiveDialog<bool>(
      context: context,
      animationStyle: motionStyle(context),
      builder: (c) => AlertDialog.adaptive(
        title: Text(c.t(PressPaige.forgetAsk)),
        content: Text(c.t(PressPaige.forgetBody)),
        actions: [
          TextButton(
            key: const ValueKey('forget-cancel'),
            onPressed: () => Navigator.of(c).pop(false),
            child: Text(c.t(PressCommon.cancel)),
          ),
          TextButton(
            key: const ValueKey('forget-confirm'),
            style: TextButton.styleFrom(foregroundColor: DutivaTokens.of(c).neg),
            onPressed: () => Navigator.of(c).pop(true),
            child: Text(c.t(PressPaige.forget)),
          ),
        ],
      ),
    );
    if (yes != true) return;
    try {
      await _core.forgetPaigeThread(t);
      Feel.commit();
      navigator.pop();
    } on Failure catch (f) {
      messenger.showSnackBar(SnackBar(content: Text(words(paigeTrouble(f)))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final tk = DutivaTokens.of(context);
    final local = _thread?.startsWith('local-') ?? false;
    final newest = _messages.lastIndexWhere((m) => m.role != 'user');
    return DutivaPage(
      title: context.t(PressPaige.name),
      actions: [
        IconButton(
          key: const ValueKey('paige-forget'),
          tooltip: context.t(PressPaige.forget),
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
                  brain: widget.workspace.core.paigeBrain,
                  port: widget.workspace.models,
                  assistant: const Msg('Paige', 'Paige'),
                  warmUp: warmUpOf(widget.workspace.models),
                ),
                if (_messages.isEmpty && _crisis == null) Quiet(context.t(PressPaige.intro)),
                for (final (i, m) in _messages.indexed)
                  if (m.role == 'user')
                    _Bubble(message: m, onUndo: null)
                  else
                    Column(
                      key: i == newest ? _follow.newest : null,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _Bubble(message: m, onUndo: local ? null : _undo),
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
                    child: Quiet('${context.t(PressPaige.sources)}: ${_sources.join(' · ')}'),
                  ),
                if (_crisis case final c?) CrisisCard(reply: c.reply, others: c.others),
                if (_busy) Quiet(context.t(PressPaige.thinking)),
                if (_error != null) FormError(context.t(_error!)),
                if (_suggests.isNotEmpty && !_busy)
                  Wrap(
                    spacing: Space.sm,
                    children: [
                      for (final s in _suggests)
                        ActionChip(label: Text(s), onPressed: () => _send(s)),
                    ],
                  ),
              ],
            ),
          ),
          if (_files.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.lg, 0),
              child: Wrap(
                spacing: Space.sm,
                runSpacing: Space.xs,
                children: [
                  for (final (i, f) in _files.indexed)
                    InputChip(
                      key: ValueKey('file-${f.name}'),
                      label: Text(f.name),
                      deleteButtonTooltipMessage: context.tf(PressHelp.removeFile, {
                        'name': f.name,
                      }),
                      onDeleted: () => setState(() => _files = [..._files]..removeAt(i)),
                    ),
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
                IconButton(
                  key: const ValueKey('paige-attach'),
                  tooltip: '${context.t(PressHelp.attach)}. ${context.t(PressHelp.attachHint)}',
                  icon: const Icon(LucideIcons.paperclip),
                  onPressed: _busy ? null : _attach,
                ),
                Expanded(
                  child: SendOnEnter(
                    controller: _text,
                    enabled: !_busy,
                    onSend: _send,
                    child: TextField(
                      key: const ValueKey('paige-text'),
                      controller: _text,
                      minLines: 1,
                      maxLines: 5,
                      textInputAction: TextInputAction.newline,
                      decoration: InputDecoration(
                        hintText: onComputer
                            ? '${context.t(PressPaige.askHint)} · ${context.t(ConversationText.enterSends)}'
                            : context.t(PressPaige.askHint),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('paige-send'),
                  tooltip: context.t(PressPaige.send),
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
  const _Bubble({required this.message, required this.onUndo});
  final PressPaigeMessage message;
  final Future<void> Function(PressPaigeMessage)? onUndo;

  @override
  Widget build(BuildContext context) {
    final t = DutivaTokens.of(context);
    final mine = message.role == 'user';
    final a = message.action;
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
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (mine)
              CopyableText(message.content)
            else
              MarkdownText(message.content, onLink: (u) => openLinkOrTell(context, u)),
            if (a != null && a.ok) ...[
              const SizedBox(height: Space.sm),
              Row(
                children: [
                  Icon(LucideIcons.check, size: 16, color: t.text2),
                  const SizedBox(width: Space.xs),
                  Expanded(
                    child: Quiet(
                      '${context.t(a.undone ? PressPaige.undone : PressPaige.did)}: ${a.detail}',
                    ),
                  ),
                  if (!a.undone && onUndo != null && message.messageId != null)
                    TextButton(
                      key: ValueKey('undo-${message.messageId}'),
                      onPressed: () => onUndo!(message),
                      child: Text(context.t(PressPaige.undo)),
                    ),
                ],
              ),
            ],
          ],
        ),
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
  Widget build(BuildContext context) => PressCard(
    key: const ValueKey('crisis-card'),
    title: context.t(PressPaige.crisisTitle),
    children: [
      Semantics(liveRegion: true, child: Text(reply)),
      const SizedBox(height: Space.md),
      Wrap(
        spacing: Space.sm,
        runSpacing: Space.sm,
        children: [
          if (others)
            FilledButton(
              onPressed: () => openLinkOrTell(context, Uri.parse('tel:911')),
              child: Text(context.t(PressPaige.call911)),
            ),
          FilledButton.tonal(
            onPressed: () => openLinkOrTell(context, Uri.parse('tel:988')),
            child: Text(context.t(PressPaige.call988)),
          ),
        ],
      ),
    ],
  );
}
