// Vigil (ADR-0024, decision 5; ADR-0018): its conversations and a
// conversation. The core builds every turn and files every reply; the app
// only runs a turn on this device's model when Vigil thinks here. A crisis
// message reaches no model anywhere: the core gives the fixed reply, and the
// card offers 988 (and 911 when someone else is in danger). What Vigil
// proposes waits in the review queue on Watch; nothing runs from here.
// A message may carry up to four files: images go to Vigil on Dutiva only,
// text files to any model; the core checks them and a conversation keeps
// their names, never their bytes.
//
// Vigil opens from the button at the top of every page rather than a sixth
// tab: a phone's bottom bar holds five destinations (AGENTS.md rule 8).
//
// A conversation opens at its newest message and follows a new reply to
// its start; an answer keeps a readable width, copies, and asks for the
// rest when it stopped too soon; on a computer Enter sends (the Advisor
// audit, 2026-11-30, for every assistant).

import 'package:dutiva_assistant/dutiva_assistant.dart'
    show AnswerWidth, ConversationFollow, ReplyTools, SendOnEnter;
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/markdown.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_device_ai/dutiva_device_ai.dart' show DeviceSetupGate;
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/sentinel.dart';
import 'package:file_selector/file_selector.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'core_port.dart';
import 'device_model.dart';
import 'local_core.dart' show testingBuildCode;
import 'ui.dart';
import 'vigil_settings.dart';
import 'workspace.dart';

/// Sends one message where Vigil thinks. Returns the core's reply, or throws
/// its [Failure]; a device with no model throws `rejected`/`no_device_model`.
Future<SentinelVigilReply> askVigil(
  CorePort core,
  DeviceModels models, {
  required String? threadId,
  required String text,
  required String lang,
  List<SentinelAttachment> files = const [],
}) async {
  final brain = await core.vigilBrain();
  if (brain != 'device') return core.vigilSend(threadId, text, lang, files);
  final turn = await core.vigilLocalTurn(threadId, text, lang, files);
  if (turn.kind == 'crisis') {
    return SentinelVigilReply(
      kind: 'crisis',
      reply: turn.crisisReply ?? '',
      others: turn.others,
      sources: const [],
    );
  }
  final engine = await models.ready();
  if (engine == null) throw const Failure(kind: FailureKind.rejected, code: 'no_device_model');
  final answer = await engine.answer(turn.lines, lang: lang);
  return core.vigilLocalAnswer(threadId, text, answer, [for (final f in files) f.name]);
}

/// The system's file picker, for what Vigil reads: images and text files.
Future<List<SentinelAttachment>> pickVigilFiles() async {
  const group = XTypeGroup(
    label: 'files',
    extensions: ['png', 'jpg', 'jpeg', 'webp', 'gif', 'txt', 'md', 'csv', 'json', 'xml', 'log'],
    mimeTypes: [
      'image/png',
      'image/jpeg',
      'image/webp',
      'image/gif',
      'text/plain',
      'text/markdown',
      'text/csv',
      'application/json',
      'application/xml',
      'text/xml',
    ],
    uniformTypeIdentifiers: [
      'public.png',
      'public.jpeg',
      'org.webmproject.webp',
      'com.compuserve.gif',
      'public.plain-text',
      'net.daringfireball.markdown',
      'public.comma-separated-values-text',
      'public.json',
      'public.xml',
      'public.log',
    ],
  );
  final files = await openFiles(acceptedTypeGroups: const [group]);
  return [for (final f in files) SentinelAttachment(name: f.name, bytes: await f.readAsBytes())];
}

/// The picker the conversation uses; a test swaps it.
@visibleForTesting
Future<List<SentinelAttachment>> Function() vigilFilePicker = pickVigilFiles;

/// What went wrong with Vigil, in words.
Msg vigilTrouble(Failure f) => switch ((f.kind, f.code)) {
  (_, testingBuildCode) => SentinelCommon.testingUnavailable,
  (FailureKind.offline, _) => SentinelVigil.errOffline,
  (_, 'no_device_model') => SentinelVigil.errNoDeviceModel,
  (_, 'message_too_long') => SentinelVigil.errTooLong,
  (_, 'rate_limited') => SentinelVigil.errLimit,
  (_, 'vigil_unavailable' || 'no_route' || 'no_key') => SentinelVigil.errNotReady,
  (_, 'own_model_unreachable' || 'needs_key' || 'own_model_missing') => SentinelVigil.errOwn,
  (_, 'attach_too_many') => SentinelVigil.attachTooMany,
  (_, 'attach_too_large' || 'attach_too_much_text') => SentinelVigil.attachTooLarge,
  (_, 'attach_unsupported') => SentinelVigil.attachUnsupported,
  (_, 'image_dutiva_only') => SentinelVigil.attachImageDutiva,
  (_, 'image_unsupported') => SentinelVigil.attachImageNotReady,
  _ => SentinelVigil.errGeneric,
};

/// The button at the top of every page that opens Vigil.
class VigilButton extends StatelessWidget {
  const VigilButton({super.key, required this.workspace});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) => IconButton(
    key: const ValueKey('open-vigil'),
    tooltip: context.t(SentinelVigil.ask),
    icon: const Icon(LucideIcons.sparkles),
    onPressed: () => open(context, VigilScreen(workspace: workspace)),
  );
}

/// Vigil's conversations.
class VigilScreen extends StatefulWidget {
  const VigilScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<VigilScreen> createState() => _VigilScreenState();
}

class _VigilScreenState extends State<VigilScreen> {
  List<SentinelVigilThread> _threads = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final t = await widget.workspace.core.vigilThreads();
    if (mounted) setState(() => _threads = t);
  }

  Future<void> _open(String? threadId) async {
    await open(context, ConversationScreen(workspace: widget.workspace, threadId: threadId));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final fr = context.isFrench;
    return SentinelScreen(
      title: context.t(SentinelVigil.name),
      actions: [
        IconButton(
          key: const ValueKey('vigil-settings'),
          tooltip: context.t(SentinelVigil.thinksTitle),
          icon: const Icon(LucideIcons.cpu),
          onPressed: () => open(
            context,
            VigilSettings(core: widget.workspace.core, models: widget.workspace.models),
          ),
        ),
      ],
      children: [
        Quiet(context.t(SentinelVigil.intro)),
        const SizedBox(height: Space.md),
        FilledButton.icon(
          key: const ValueKey('vigil-new'),
          icon: const Icon(LucideIcons.messageSquarePlus),
          onPressed: () => _open(null),
          label: Text(context.t(SentinelVigil.newConversation)),
        ),
        const SizedBox(height: Space.lg),
        SentinelCard(
          title: context.t(SentinelVigil.conversations),
          children: [
            if (_threads.isEmpty) Quiet(context.t(SentinelVigil.noConversations)),
            for (final t in _threads)
              RecordTile(
                key: ValueKey('thread-${t.id}'),
                title: t.title.isEmpty ? context.t(SentinelVigil.defaultThread) : t.title,
                subtitle: [
                  if (t.updatedAt != null) formatDay(t.updatedAt!.substring(0, 10), french: fr),
                  if (t.local) context.t(SentinelVigil.onDevice),
                ].join(' · '),
                onTap: () => _open(t.id),
              ),
          ],
        ),
      ],
    );
  }
}

/// One conversation with Vigil.
class ConversationScreen extends StatefulWidget {
  const ConversationScreen({super.key, required this.workspace, this.threadId});
  final Workspace workspace;
  final String? threadId;

  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen> {
  late String? _thread = widget.threadId;
  List<SentinelVigilMessage> _messages = const [];
  List<String> _sources = const [];
  SentinelVigilReply? _crisis;
  final _text = TextEditingController();
  final _follow = ConversationFollow();
  List<SentinelAttachment> _files = const [];
  bool _busy = false;
  Msg? _error;

  CorePort get _core => widget.workspace.core;

  Future<void> _attach() async {
    final picked = await vigilFilePicker();
    if (picked.isEmpty || !mounted) return;
    setState(() {
      _files = [..._files, ...picked];
      _error = _files.length > 4 ? SentinelVigil.attachTooMany : null;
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
    final m = await _core.vigilMessages(t);
    if (!mounted) return;
    setState(() => _messages = m);
    reply ? _follow.toNewest() : _follow.toEnd();
  }

  /// Sends the box's words and files, or [said] alone (Continue).
  Future<void> _send([String? said]) async {
    final text = (said ?? _text.text).trim();
    final files = said == null ? _files : const <SentinelAttachment>[];
    if (text.isEmpty && files.isEmpty || _busy) return;
    final lang = context.isFrench ? 'fr' : 'en';
    setState(() {
      _busy = true;
      _error = null;
      _crisis = null;
    });
    _follow.toEnd();
    try {
      final r = await askVigil(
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
        await _load(reply: true);
        // A proposal waits on Watch: the review inbox shows it at once.
        if (r.suggestionId != null) await widget.workspace.changed();
      }
    } on Failure catch (f) {
      setState(() => _error = vigilTrouble(f));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _forget() async {
    final t = _thread;
    if (t == null) return;
    final navigator = Navigator.of(context);
    await _core.forgetVigilThread(t);
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final tk = DutivaTokens.of(context);
    final local = _thread?.startsWith('local-') ?? false;
    final newest = _messages.lastIndexWhere((m) => m.role != 'user');
    return DutivaPage(
      title: context.t(SentinelVigil.name),
      actions: [
        if (local)
          IconButton(
            key: const ValueKey('vigil-forget'),
            tooltip: context.t(SentinelVigil.forget),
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
                  brain: widget.workspace.core.vigilBrain,
                  port: widget.workspace.models,
                  assistant: const Msg('Vigil', 'Vigil'),
                  warmUp: warmUpOf(widget.workspace.models),
                ),
                if (_messages.isEmpty && _crisis == null) Quiet(context.t(SentinelVigil.intro)),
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
                    child: Quiet('${context.t(SentinelVigil.sources)}: ${_sources.join(' · ')}'),
                  ),
                if (_crisis case final c?) CrisisCard(reply: c.reply, others: c.others),
                if (_busy) Quiet(context.t(SentinelVigil.thinking)),
                if (_error != null) FormError(context.t(_error!)),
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
                      deleteButtonTooltipMessage: context.tf(SentinelVigil.removeFile, {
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
                  key: const ValueKey('vigil-attach'),
                  tooltip:
                      '${context.t(SentinelVigil.attach)}. ${context.t(SentinelVigil.attachHint)}',
                  icon: const Icon(LucideIcons.paperclip),
                  onPressed: _busy ? null : _attach,
                ),
                Expanded(
                  child: SendOnEnter(
                    controller: _text,
                    enabled: !_busy,
                    onSend: _send,
                    child: TextField(
                      key: const ValueKey('vigil-text'),
                      controller: _text,
                      minLines: 1,
                      maxLines: 5,
                      textInputAction: TextInputAction.newline,
                      decoration: InputDecoration(
                        hintText: onComputer
                            ? '${context.t(SentinelVigil.askHint)} · ${context.t(ConversationText.enterSends)}'
                            : context.t(SentinelVigil.askHint),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('vigil-send'),
                  tooltip: context.t(SentinelVigil.send),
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
  final SentinelVigilMessage message;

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
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (mine)
              SelectableText(message.content)
            else
              MarkdownText(message.content, onLink: (url) => launchUrl(Uri.parse(url))),
            if (message.suggestionId != null) ...[
              const SizedBox(height: Space.sm),
              Row(
                key: ValueKey('proposed-${message.suggestionId}'),
                children: [
                  Icon(LucideIcons.inbox, size: 16, color: t.text2),
                  const SizedBox(width: Space.xs),
                  Expanded(child: Quiet(context.t(SentinelVigil.proposed))),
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
  Widget build(BuildContext context) => SentinelCard(
    key: const ValueKey('crisis-card'),
    title: context.t(SentinelVigil.crisisTitle),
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
              child: Text(context.t(SentinelVigil.call911)),
            ),
          FilledButton.tonal(
            onPressed: () => launchUrl(Uri.parse('tel:988')),
            child: Text(context.t(SentinelVigil.call988)),
          ),
        ],
      ),
    ],
  );
}
